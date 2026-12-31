import { createPrivateKey, createPublicKey, webcrypto, X509Certificate } from "node:crypto";
import * as asn1js from "asn1js";
import * as pkijs from "pkijs";
import { BrasilInterfaceCryptoError } from "./icpCertificate.js";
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

export interface CmsSignature {
	signature: Uint8Array;
	format: "cms_detached_der";
	hashAlgorithm: HashAlgorithm;
	signerSubject: string;
	signerSerialNumber: string;
}

const OLD_FORMAT =
	"this .pfx uses an old encryption format (RC2 or 3DES) that WebCrypto cannot open; convert it with: " +
	"openssl pkcs12 -legacy -in old.pfx -nodes | openssl pkcs12 -export -out new.pfx";

/** The RFC 7292 appendix C algorithms (RC4, 3DES and RC2 with SHA-1), which WebCrypto does not have. */
const OLD_PBE_PREFIX = "1.2.840.113549.1.12.1.";

class OldFormatError extends Error {}

function rejectOldFormat(algorithmId: string | undefined): void {
	if (algorithmId?.startsWith(OLD_PBE_PREFIX)) {
		throw new OldFormatError();
	}
}

const ALLOWED_HASHES = new Set<string>(["SHA-256", "SHA-384", "SHA-512"]);

function ensureCryptoEngine(): void {
	const subtle = webcrypto.subtle as unknown as SubtleCrypto;
	pkijs.setEngine(
		"nodeWebCrypto",
		new pkijs.CryptoEngine({
			name: "nodeWebCrypto",
			crypto: webcrypto as unknown as Crypto,
			subtle,
		}),
	);
}

function toArrayBuffer(u8: Uint8Array): ArrayBuffer {
	const out = new ArrayBuffer(u8.byteLength);
	new Uint8Array(out).set(u8);
	return out;
}

async function extractKeyAndCerts(
	pfxObj: pkijs.PFX,
	passwordBuf: ArrayBuffer,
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
			rejectOldFormat(encrypted.encryptedContentInfo.contentEncryptionAlgorithm.algorithmId);
		}
	}
	await authSafe.parseInternalValues({ safeContents: scParams });

	let privateKeyDer: ArrayBuffer | null = null;
	const certs: pkijs.Certificate[] = [];

	const safes = authSafe.parsedValue?.safeContents ?? [];
	for (const sc of safes) {
		const bags = sc.value?.safeBags ?? [];
		for (const bag of bags) {
			if (bag.bagId === "1.2.840.113549.1.12.10.1.2" && bag.bagValue instanceof pkijs.PKCS8ShroudedKeyBag) {
				rejectOldFormat(bag.bagValue.encryptionAlgorithm.algorithmId);
				await bag.bagValue.parseInternalValues({ password: passwordBuf });
				const parsedKey = bag.bagValue.parsedValue;
				if (parsedKey instanceof pkijs.PrivateKeyInfo) {
					privateKeyDer = parsedKey.toSchema().toBER(false);
				}
			} else if (bag.bagId === "1.2.840.113549.1.12.10.1.1" && bag.bagValue instanceof pkijs.PrivateKeyInfo) {
				privateKeyDer = bag.bagValue.toSchema().toBER(false);
			} else if (bag.bagId === "1.2.840.113549.1.12.10.1.3" && bag.bagValue instanceof pkijs.CertBag) {
				if (bag.bagValue.parsedValue instanceof pkijs.Certificate) {
					certs.push(bag.bagValue.parsedValue);
				}
			}
		}
	}
	if (!privateKeyDer || certs.length === 0) {
		return null;
	}
	return { privateKeyDer, certs };
}

export async function signCms(input: CmsSignInput): Promise<CmsSignature> {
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
	const hashAlgorithm: HashAlgorithm = input.hashAlgorithm ?? "SHA-256";
	if (!ALLOWED_HASHES.has(hashAlgorithm)) {
		throw new BrasilInterfaceCryptoError(
			"invalid_argument",
			"cmsSign.sign",
			"unsupported hash algorithm",
			"cmsSign.R4",
			"hash_algorithm",
		);
	}

	ensureCryptoEngine();

	let extracted: { privateKeyDer: ArrayBuffer; certs: pkijs.Certificate[] } | null = null;
	try {
		const asn1 = asn1js.fromBER(toArrayBuffer(input.pfx));
		if (asn1.offset === -1) {
			throw new Error("invalid ASN.1");
		}
		const pwBuf = toArrayBuffer(Buffer.from(pw, "utf8"));
		const pfxObj = new pkijs.PFX({ schema: asn1.result });
		await pfxObj.parseInternalValues({ password: pwBuf });
		extracted = await extractKeyAndCerts(pfxObj, pwBuf);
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
			"PKCS#12 missing key or certificate",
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
				}),
			],
			certificates: extracted.certs,
		});

		await cmsSigned.sign(
			cryptoKey as unknown as CryptoKey,
			0,
			hashAlgorithm,
			toArrayBuffer(input.content),
		);

		const contentInfo = new pkijs.ContentInfo({
			contentType: "1.2.840.113549.1.7.2",
			content: cmsSigned.toSchema(true),
		});
		der = new Uint8Array(contentInfo.toSchema().toBER(false));
	} catch {
		throw new BrasilInterfaceCryptoError(
			"invalid_input",
			"cmsSign.sign",
			"failed to sign CMS payload",
			"cmsSign.R5",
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
