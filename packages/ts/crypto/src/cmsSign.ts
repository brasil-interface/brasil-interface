import { createPrivateKey, createPublicKey, webcrypto, X509Certificate } from "node:crypto";
import { types } from "node:util";
import * as asn1js from "asn1js";
import * as pkijs from "pkijs";
import { BrasilInterfaceCryptoError } from "./error.js";
import { formatName } from "./subjectName.js";

export const MAX_PFX_BYTES = 262_144;
export const MAX_PASSWORD_BYTES = 1_024;

export type HashAlgorithm = "SHA-256" | "SHA-384" | "SHA-512";

export interface CmsSignInput {
	content: Uint8Array;
	pfx: Uint8Array;
	password: string;
	hashAlgorithm?: HashAlgorithm;
}

export interface CmsSignResult {
	signature: Uint8Array;
	format: "cms_detached_der";
	hashAlgorithm: HashAlgorithm;
	signerSubject: string;
	signerSerialNumber: string;
}

const OLD_FORMAT =
	"this .pfx uses an old encryption format (RC2 or 3DES) that WebCrypto cannot open; convert it with: " +
	"openssl pkcs12 -legacy -in old.pfx -nodes | openssl pkcs12 -export -out new.pfx";

/** The RFC 7292 appendix C algorithms (RC4, 3DES and RC2 with SHA-1) and the PBES2 ciphers 3DES and RC2: WebCrypto has none. */
const OLD_CIPHERS = /^1\.2\.840\.113549\.(?:1\.12\.1\.\d+|3\.[27])$/;
const PBES2 = "1.2.840.113549.1.5.13";
const CRL_POINTS = "2.5.29.31";
const PBMAC1 = "1.2.840.113549.1.5.14";
const PBKDF2 = "1.2.840.113549.1.5.12";
const MAX_KDF_ITERATIONS = 600_000;
const MAX_TOTAL_KDF_ITERATIONS = 2_000_000;

class OldFormatError extends Error {}

/** Adds up what a .pfx asks for, before any key is derived from its password (cmsSign.R2). */
class IterationBudget {
	private total = 0;

	add(count: number): void {
		this.total += count;
		if (!(count >= 1 && count <= MAX_KDF_ITERATIONS && this.total <= MAX_TOTAL_KDF_ITERATIONS)) {
			throw new Error("too many iterations");
		}
	}

	/** Adds an encryption algorithm. One that WebCrypto does not have raises OldFormatError. */
	addAlgorithm(algorithm: pkijs.AlgorithmIdentifier): void {
		if (OLD_CIPHERS.test(algorithm.algorithmId)) {
			throw new OldFormatError();
		}
		if (algorithm.algorithmId !== PBES2) {
			throw new Error("unknown encryption");
		}
		const pbes2 = new pkijs.PBES2Params({ schema: algorithm.algorithmParams });
		if (OLD_CIPHERS.test(pbes2.encryptionScheme.algorithmId)) {
			throw new OldFormatError();
		}
		if (pbes2.keyDerivationFunc.algorithmId !== PBKDF2) {
			throw new Error("unknown key derivation");
		}
		this.add(new pkijs.PBKDF2Params({ schema: pbes2.keyDerivationFunc.algorithmParams }).iterationCount);
	}
}

const ALLOWED_HASHES = new Set<string>(["SHA-256", "SHA-384", "SHA-512"]);

function ensureCryptoEngine(): void {
	pkijs.setEngine(
		"nodeWebCrypto",
		new pkijs.CryptoEngine({
			name: "nodeWebCrypto",
			crypto: webcrypto,
		}),
	);
}

function toArrayBuffer(u8: Uint8Array): ArrayBuffer {
	const out = new ArrayBuffer(u8.byteLength);
	new Uint8Array(out).set(u8);
	return out;
}

/**
 * Whether the certificate has a CRL address that is relative to the name of its issuer, or one that cannot be read
 * (cmsSign.R2). Older versions of OpenSSL, which Node uses, copy that name once for each (CVE-2026-35189).
 * ICP-Brasil uses only full addresses.
 */
function hasRelativeCrlName(cert: pkijs.Certificate): boolean {
	return (cert.extensions ?? []).some((extension) => {
		if (extension.extnID !== CRL_POINTS) {
			return false;
		}
		const value = extension.parsedValue;
		return (
			value?.parsingError !== undefined ||
			!(value instanceof pkijs.CRLDistributionPoints) ||
			value.distributionPoints.some((point) => point.distributionPoint instanceof pkijs.RelativeDistinguishedNames)
		);
	});
}

async function extractKeyAndCerts(
	pfxObj: pkijs.PFX,
	passwordBuf: ArrayBuffer,
	budget: IterationBudget,
): Promise<{ privateKeyDer: ArrayBuffer; certs: pkijs.Certificate[] } | null> {
	const authSafe = pfxObj.parsedValue?.authenticatedSafe;
	if (!authSafe) {
		return null;
	}
	const scParams = authSafe.safeContents.map((sc) =>
		sc.contentType === pkijs.ContentInfo.ENCRYPTED_DATA ? { password: passwordBuf } : {},
	);
	for (const sc of authSafe.safeContents) {
		if (sc.contentType === pkijs.ContentInfo.ENCRYPTED_DATA) {
			// A copy: pkijs empties a schema when it reads it.
			const { result } = asn1js.fromBER(sc.content.toBER());
			const encrypted = new pkijs.EncryptedData({ schema: result });
			budget.addAlgorithm(encrypted.encryptedContentInfo.contentEncryptionAlgorithm);
		}
	}
	await authSafe.parseInternalValues({ safeContents: scParams });

	const keys: ArrayBuffer[] = [];
	const certs: pkijs.Certificate[] = [];

	const safes = authSafe.parsedValue?.safeContents ?? [];
	for (const sc of safes) {
		const bags = sc.value?.safeBags ?? [];
		for (const bag of bags) {
			if (bag.bagId === "1.2.840.113549.1.12.10.1.6") {
				throw new Error("nested safe contents");
			}
			if (bag.bagId === "1.2.840.113549.1.12.10.1.2" && bag.bagValue instanceof pkijs.PKCS8ShroudedKeyBag) {
				// A copy: pkijs empties a schema when it reads it.
				const { result } = asn1js.fromBER(bag.bagValue.encryptionAlgorithm.toSchema().toBER());
				budget.addAlgorithm(new pkijs.AlgorithmIdentifier({ schema: result }));
				await bag.bagValue.parseInternalValues({ password: passwordBuf });
				const parsedKey = bag.bagValue.parsedValue;
				if (parsedKey instanceof pkijs.PrivateKeyInfo) {
					keys.push(parsedKey.toSchema().toBER(false));
				}
			} else if (bag.bagId === "1.2.840.113549.1.12.10.1.1" && bag.bagValue instanceof pkijs.PrivateKeyInfo) {
				keys.push(bag.bagValue.toSchema().toBER(false));
			} else if (bag.bagId === "1.2.840.113549.1.12.10.1.3" && bag.bagValue instanceof pkijs.CertBag) {
				if (bag.bagValue.parsedValue instanceof pkijs.Certificate) {
					if (hasRelativeCrlName(bag.bagValue.parsedValue)) {
						throw new Error("a relative CRL name");
					}
					certs.push(bag.bagValue.parsedValue);
				}
			}
		}
	}
	const [privateKeyDer] = keys;
	if (!privateKeyDer || keys.length > 1 || certs.length === 0) {
		return null;
	}
	return { privateKeyDer, certs };
}

const FIELDS = new Set(["content", "pfx", "password", "hashAlgorithm"]);

/** What the types do not stop in JavaScript: a misspelled field (C-OPT-1) and a value of another type (C-OPT-2). */
function checkFields(input: CmsSignInput | null | undefined): void {
	for (const key of Object.keys(input ?? {})) {
		if (!FIELDS.has(key)) {
			throw new BrasilInterfaceCryptoError("invalid_argument", "cmsSign.sign", "unknown field", "C-OPT-1", key);
		}
	}
	for (const key of ["content", "pfx"] as const) {
		// The bytes of an ArrayBuffer or of a wider array would be read wrong, and another content signed.
		if (input?.[key] && !types.isUint8Array(input[key])) {
			throw new BrasilInterfaceCryptoError(
				"invalid_input",
				"cmsSign.sign",
				`${key} must be a Uint8Array`,
				"cmsSign.R1",
				key,
			);
		}
	}
	const password: unknown = input?.password ?? "";
	if (typeof password !== "string") {
		throw new BrasilInterfaceCryptoError(
			"invalid_argument",
			"cmsSign.sign",
			"password must be text",
			"cmsSign.R1",
			"password",
		);
	}
}

/**
 * Signs the content with an A1 .pfx and returns a detached CMS signature in DER.
 *
 * It does NOT check the certificate: it signs with an expired, revoked or untrusted one too
 * (cmsSign.R6). This package has no function that checks one (DEC-601). Check it before you sign,
 * outside JavaScript: with `icpCertificate.inspect` of this project in another language.
 *
 * @example
 * const signed = await signCms({ content, pfx, password });
 */
export async function signCms(input: CmsSignInput): Promise<CmsSignResult> {
	checkFields(input);
	if (!input?.content || input.content.byteLength === 0) {
		throw new BrasilInterfaceCryptoError(
			"invalid_input",
			"cmsSign.sign",
			"content must not be empty",
			"cmsSign.R1",
			"content",
		);
	}
	if (!input.pfx || input.pfx.byteLength === 0) {
		throw new BrasilInterfaceCryptoError(
			"invalid_input",
			"cmsSign.sign",
			"pfx must not be empty",
			"cmsSign.R1",
			"pfx",
		);
	}
	if (input.pfx.byteLength > MAX_PFX_BYTES) {
		throw new BrasilInterfaceCryptoError(
			"invalid_input",
			"cmsSign.sign",
			"pfx exceeds maximum size",
			"cmsSign.R1",
			"pfx",
		);
	}
	const pw = input.password ?? "";
	if (Buffer.byteLength(pw, "utf8") > MAX_PASSWORD_BYTES) {
		throw new BrasilInterfaceCryptoError(
			"invalid_argument",
			"cmsSign.sign",
			"password exceeds maximum size",
			"cmsSign.R1",
			"password",
		);
	}
	if (pw.includes("\0")) {
		throw new BrasilInterfaceCryptoError(
			"invalid_argument",
			"cmsSign.sign",
			"password must not have a NUL character",
			"cmsSign.R1",
			"password",
		);
	}
	const hashAlgorithm: HashAlgorithm = input.hashAlgorithm ?? "SHA-256";
	if (!ALLOWED_HASHES.has(hashAlgorithm)) {
		throw new BrasilInterfaceCryptoError(
			"invalid_argument",
			"cmsSign.sign",
			"unsupported hash algorithm",
			"cmsSign.R4",
			"hashAlgorithm",
		);
	}

	// Before the first wait: the caller may change its bytes meanwhile.
	const content = toArrayBuffer(input.content);
	ensureCryptoEngine();

	let extracted: { privateKeyDer: ArrayBuffer; certs: pkijs.Certificate[] } | null = null;
	try {
		const asn1 = asn1js.fromBER(toArrayBuffer(input.pfx));
		if (asn1.offset !== input.pfx.byteLength) {
			throw new Error("invalid ASN.1, or data after the file");
		}
		const pwBuf = toArrayBuffer(Buffer.from(pw, "utf8"));
		const pfxObj = new pkijs.PFX({ schema: asn1.result });
		const budget = new IterationBudget();
		if (!pfxObj.macData || pfxObj.macData.mac.digestAlgorithm.algorithmId === PBMAC1) {
			throw new Error("no MAC, or one with a count of its own");
		}
		budget.add(pfxObj.macData.iterations ?? 1);
		await pfxObj.parseInternalValues({ password: pwBuf });
		extracted = await extractKeyAndCerts(pfxObj, pwBuf, budget);
	} catch (err) {
		throw new BrasilInterfaceCryptoError(
			"invalid_input",
			"cmsSign.sign",
			err instanceof OldFormatError ? OLD_FORMAT : "failed to open PKCS#12 container",
			"cmsSign.R2",
			"pfx",
		);
	}

	if (!extracted) {
		throw new BrasilInterfaceCryptoError(
			"invalid_input",
			"cmsSign.sign",
			"PKCS#12 must have one private key and its certificate",
			"cmsSign.R2",
			"pfx",
		);
	}

	let signerCert: pkijs.Certificate | undefined;
	let nodeCert: X509Certificate | undefined;
	try {
		const privObj = createPrivateKey({
			key: Buffer.from(extracted.privateKeyDer),
			format: "der",
			type: "pkcs8",
		});
		const expectedSpki = createPublicKey(privObj).export({ format: "der", type: "spki" });
		for (const candidate of extracted.certs) {
			const cDer = new Uint8Array(candidate.toSchema().toBER(false));
			const cNode = new X509Certificate(cDer);
			const cSpki = cNode.publicKey.export({ format: "der", type: "spki" });
			if (cSpki.equals(expectedSpki)) {
				signerCert = candidate;
				nodeCert = cNode;
				break;
			}
		}
	} catch {
		throw new BrasilInterfaceCryptoError(
			"invalid_input",
			"cmsSign.sign",
			"failed to match private key to certificate",
			"cmsSign.R2",
			"pfx",
		);
	}

	if (!signerCert || !nodeCert) {
		throw new BrasilInterfaceCryptoError(
			"invalid_input",
			"cmsSign.sign",
			"PKCS#12 missing matching certificate for private key",
			"cmsSign.R2",
			"pfx",
		);
	}
	if (
		nodeCert.publicKey.asymmetricKeyType !== "rsa" ||
		(nodeCert.publicKey.asymmetricKeyDetails?.modulusLength ?? 0) < 2048
	) {
		throw new BrasilInterfaceCryptoError(
			"invalid_input",
			"cmsSign.sign",
			"signing key must be RSA >= 2048 bits",
			"cmsSign.R3",
			"pfx",
		);
	}

	let der: Uint8Array;
	let signerSubject: string;
	try {
		signerSubject = formatName(signerCert.subject);
		const cryptoKey = await webcrypto.subtle.importKey(
			"pkcs8",
			extracted.privateKeyDer,
			{ name: "RSASSA-PKCS1-v1_5", hash: { name: hashAlgorithm } },
			false,
			["sign"],
		);

		const digest = await webcrypto.subtle.digest(hashAlgorithm, content);
		// Without signed attributes the signature covers the bare content, and also fits another
		// document. In DER order, as pkijs does not sort them.
		const signedAttrs = new pkijs.SignedAndUnsignedAttributes({
			type: 0,
			attributes: [
				new pkijs.Attribute({
					type: "1.2.840.113549.1.9.3", // contentType
					values: [new asn1js.ObjectIdentifier({ value: "1.2.840.113549.1.7.1" })],
				}),
				new pkijs.Attribute({
					type: "1.2.840.113549.1.9.5", // signingTime
					values: [new asn1js.UTCTime({ valueDate: new Date() })],
				}),
				new pkijs.Attribute({
					type: "1.2.840.113549.1.9.4", // messageDigest
					values: [new asn1js.OctetString({ valueHex: digest })],
				}),
			],
		});

		const cmsSigned = new pkijs.SignedData({
			version: 1,
			encapContentInfo: new pkijs.EncapsulatedContentInfo({
				eContentType: "1.2.840.113549.1.7.1",
			}),
			signerInfos: [
				new pkijs.SignerInfo({
					version: 1,
					sid: new pkijs.IssuerAndSerialNumber({
						issuer: signerCert.issuer,
						serialNumber: signerCert.serialNumber,
					}),
					signedAttrs,
				}),
			],
			certificates: extracted.certs,
		});

		await cmsSigned.sign(
			cryptoKey,
			0,
			hashAlgorithm,
			content,
		);

		const contentInfo = new pkijs.ContentInfo({
			contentType: "1.2.840.113549.1.7.2",
			content: cmsSigned.toSchema(true),
		});
		der = new Uint8Array(contentInfo.toSchema().toBER(false));
		// A damaged key signs too, and nobody can check that signature.
		const signed = new pkijs.SignedData({ schema: pkijs.ContentInfo.fromBER(toArrayBuffer(der)).content });
		if (!(await signed.verify({ signer: 0, data: content }))) {
			throw new Error("the signature does not match the certificate");
		}
	} catch {
		throw new BrasilInterfaceCryptoError(
			"invalid_input",
			"cmsSign.sign",
			"failed to sign CMS payload",
			"cmsSign.R2",
			"pfx",
		);
	}

	const serial = nodeCert.serialNumber.toLowerCase().replace(/^0+/, "") || "0";

	return {
		signature: der,
		format: "cms_detached_der",
		hashAlgorithm,
		signerSubject,
		signerSerialNumber: serial,
	};
}
