import { readFileSync } from "node:fs";
import { resolve } from "node:path";
import * as pkijs from "pkijs";
import { describe, expect, it } from "vitest";
import { signCms } from "../src/cmsSign.js";
import { BrasilInterfaceCryptoError } from "../src/icpCertificate.js";

interface SharedCase {
	id: string;
	legacyPfx?: string;
	args: [{ contentUtf8: string; pfxBase64: string; password: string; hashAlgorithm?: "SHA-384" }];
	expect: {
		returns?: {
			format: string;
			hashAlgorithm: string;
			signerSubject: string;
			signerSerialNumber: string;
		};
		error?: { kind: string; rule: string; field: string };
	};
}

const casesPath = resolve(import.meta.dirname, "../../../../spec/cases/cmsSign.json");
const doc = JSON.parse(readFileSync(casesPath, "utf8")) as { cases: SharedCase[] };

function run(tc: SharedCase) {
	const [arg] = tc.args;
	return signCms({
		content: Buffer.from(arg.contentUtf8),
		pfx: Buffer.from(arg.pfxBase64, "base64"),
		password: arg.password,
		...(arg.hashAlgorithm && { hashAlgorithm: arg.hashAlgorithm }),
	});
}

async function failure(tc: SharedCase): Promise<BrasilInterfaceCryptoError> {
	const err = await run(tc).then(
		() => null,
		(e: unknown) => e,
	);
	expect(err).toBeInstanceOf(BrasilInterfaceCryptoError);
	return err as BrasilInterfaceCryptoError;
}

describe("cmsSign shared cases", () => {
	for (const tc of doc.cases) {
		if (tc.legacyPfx) {
			// cmsSign.R2: WebCrypto has no RC2 and no 3DES, so TypeScript refuses these files.
			it(`${tc.id} is refused with the way to convert it`, async () => {
				const err = await failure(tc);
				expect([err.kind, err.rule, err.field]).toEqual(["invalid_input", "cmsSign.R2", "pfx"]);
				expect(err.message).toContain("old encryption format");
				expect(err.message).toContain("openssl pkcs12 -legacy");
			});
			continue;
		}
		it(tc.id, async () => {
			if (tc.expect.error) {
				const err = await failure(tc);
				expect({ kind: err.kind, rule: err.rule, field: err.field }).toEqual(tc.expect.error);
				expect(err.message).not.toContain("old encryption format");
				const { password } = tc.args[0];
				expect(password !== "" && err.message.includes(password)).toBe(false);
				return;
			}
			const { signature, ...rest } = await run(tc);
			// The signature covers signed attributes, and those cover the content.
			const info = pkijs.ContentInfo.fromBER(new Uint8Array(signature).buffer);
			const signed = new pkijs.SignedData({ schema: info.content });
			const data = new Uint8Array(Buffer.from(tc.args[0].contentUtf8)).buffer;
			expect(await signed.verify({ signer: 0, data, checkChain: false })).toBe(true);
			expect(signed.signerInfos[0]?.signedAttrs?.attributes.map((a) => a.type)).toContain(
				"1.2.840.113549.1.9.4",
			);
			expect(rest).toEqual(tc.expect.returns);
		});
	}
});
