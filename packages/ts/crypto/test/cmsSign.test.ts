import { execFileSync } from "node:child_process";
import { appendFileSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { describe, expect, it } from "vitest";
import { signCms } from "../src/cmsSign.js";
import { BrasilInterfaceCryptoError } from "../src/error.js";

function makeTestPfx(bits: number, password: string, otherPem = ""): { pfx: Uint8Array; certPem: Uint8Array } {
	const dir = mkdtempSync(join(tmpdir(), "ts-cms-"));
	try {
		const key = join(dir, "k.pem");
		const crt = join(dir, "c.pem");
		const pfx = join(dir, "a1.p12");
		execFileSync("openssl", [
			"req",
			"-x509",
			"-newkey",
			`rsa:${bits}`,
			"-nodes",
			"-keyout",
			key,
			"-out",
			crt,
			"-subj",
			"/CN=TEST-ONLY A1 Signer",
			"-days",
			"365",
			"-set_serial",
			"0x1234",
			"-addext",
			"keyUsage=critical,digitalSignature,nonRepudiation",
		]);
		appendFileSync(crt, otherPem);
		execFileSync("openssl", [
			"pkcs12",
			"-export",
			"-inkey",
			key,
			"-in",
			crt,
			"-out",
			pfx,
			"-passout",
			`pass:${password}`,
		]);
		return { pfx: readFileSync(pfx), certPem: readFileSync(crt) };
	} finally {
		rmSync(dir, { recursive: true, force: true });
	}
}

describe("cmsSign.sign", () => {
	it("signs detached CMS and verifies with openssl", async () => {
		const { pfx, certPem } = makeTestPfx(2048, "test-only-pass");
		const content = Buffer.from("TEST-ONLY document payload for detached CMS signing");
		const res = await signCms({ content, pfx, password: "test-only-pass" });
		expect(res.format).toBe("cms_detached_der");
		expect(res.hashAlgorithm).toBe("SHA-256");
		expect(res.signerSubject).toBe("CN=TEST-ONLY A1 Signer");
		expect(res.signerSerialNumber).toBe("1234");

		const dir = mkdtempSync(join(tmpdir(), "ts-cms-ver-"));
		try {
			const doc = join(dir, "doc.bin");
			const p7s = join(dir, "sig.p7s");
			const ca = join(dir, "ca.pem");
			const out = join(dir, "out.bin");
			writeFileSync(doc, content);
			writeFileSync(p7s, res.signature);
			writeFileSync(ca, certPem);
			execFileSync("openssl", [
				"cms",
				"-verify",
				"-binary",
				"-inform",
				"DER",
				"-in",
				p7s,
				"-content",
				doc,
				"-CAfile",
				ca,
				"-no_check_time",
				"-out",
				out,
			]);

			writeFileSync(doc, Buffer.from("TAMPERED"));
			expect(() =>
				execFileSync("openssl", [
					"cms",
					"-verify",
					"-binary",
					"-inform",
					"DER",
					"-in",
					p7s,
					"-content",
					doc,
					"-CAfile",
					ca,
					"-no_check_time",
					"-out",
					out,
				]),
			).toThrow();
		} finally {
			rmSync(dir, { recursive: true, force: true });
		}
	});

	it("signs the bytes of the call, also when the caller changes them while it runs", async () => {
		const { pfx, certPem } = makeTestPfx(2048, "test-only-pass");
		const content = Buffer.from("first");
		const running = signCms({ content, pfx, password: "test-only-pass" });
		content.fill("x");
		const dir = mkdtempSync(join(tmpdir(), "ts-cms-copy-"));
		try {
			writeFileSync(join(dir, "doc"), "first");
			writeFileSync(join(dir, "sig"), (await running).signature);
			writeFileSync(join(dir, "ca"), certPem);
			const args = ["cms", "-verify", "-binary", "-inform", "DER", "-purpose", "any"];
			const files = ["-in", "sig", "-content", "doc", "-CAfile", "ca", "-out", "out"];
			execFileSync("openssl", [...args, ...files], { cwd: dir, stdio: "pipe" });
			expect(readFileSync(join(dir, "out"), "utf8")).toBe("first");
		} finally {
			rmSync(dir, { recursive: true, force: true });
		}
	});

	it("refuses an unknown field and a value of the wrong type", async () => {
		const given = { content: Buffer.from("abc"), pfx: Buffer.from("abc"), password: "test-only-pass" };
		const bytes = new Uint8Array([1, 2, 3, 4]);
		for (const [field, value, kind, rule] of [
			["hashAlgoritm", "SHA-512", "invalid_argument", "C-OPT-1"],
			["hashAlgoritm", undefined, "invalid_argument", "C-OPT-1"],
			["content", bytes.buffer, "invalid_input", "cmsSign.R1"],
			["content", new Uint16Array(bytes.buffer), "invalid_input", "cmsSign.R1"],
			["content", "a text", "invalid_input", "cmsSign.R1"],
			["pfx", "a text", "invalid_input", "cmsSign.R1"],
			["password", 1, "invalid_argument", "cmsSign.R1"],
		] as const) {
			await expect(signCms({ ...given, [field]: value })).rejects.toMatchObject({ kind, rule, field });
		}
	});

	it("rejects bad inputs without leaking password", async () => {
		const { pfx } = makeTestPfx(2048, "test-only-pass");
		const secret = "super-secret-wrong-pass-999";
		try {
			await signCms({ content: Buffer.from("abc"), pfx, password: secret });
			expect.fail("expected error");
		} catch (err) {
			expect(err).toBeInstanceOf(BrasilInterfaceCryptoError);
			const ce = err as BrasilInterfaceCryptoError;
			expect(ce.kind).toBe("invalid_input");
			expect(ce.rule).toBe("cmsSign.R2");
			expect(ce.message).not.toContain(secret);
		}

		try {
			await signCms({
				content: Buffer.from("abc"),
				pfx,
				password: "test-only-pass",
				hashAlgorithm: "SHA-1" as "SHA-256",
			});
			expect.fail("expected error");
		} catch (err) {
			const ce = err as BrasilInterfaceCryptoError;
			expect(ce.kind).toBe("invalid_argument");
			expect(ce.rule).toBe("cmsSign.R4");
		}

		const { pfx: weak } = makeTestPfx(1024, "test-only-pass");
		try {
			await signCms({ content: Buffer.from("abc"), pfx: weak, password: "test-only-pass" });
			expect.fail("expected error");
		} catch (err) {
			const ce = err as BrasilInterfaceCryptoError;
			expect(ce.kind).toBe("invalid_input");
			expect(ce.rule).toBe("cmsSign.R3");
		}
	});

	// A certificate next to the one of the signer. The key is made here, so that none is saved.
	it("refuses a file with a relative CRL name", async () => {
		const file = new URL("../../../../spec/cases/icpCertificate.json", import.meta.url);
		const { cases } = JSON.parse(readFileSync(file, "utf8")) as { cases: { id: string; args: string[] }[] };
		const signNextTo = (name: string) => {
			const other = cases.find((c) => c.id === `icpCertificate.inspect.${name}`)?.args[0];
			const { pfx } = makeTestPfx(2048, "test-only-pass", other);
			return signCms({ content: Buffer.from("abc"), pfx, password: "test-only-pass" });
		};
		expect((await signNextTo("crl_full_urls")).signature.byteLength).toBeGreaterThan(0);
		await expect(signNextTo("crl_relative_name")).rejects.toMatchObject({ kind: "invalid_input", rule: "cmsSign.R2" });
	});
});
