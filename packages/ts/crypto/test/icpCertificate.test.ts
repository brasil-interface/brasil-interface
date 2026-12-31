import { execFileSync } from "node:child_process";
import { mkdtempSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join, resolve } from "node:path";
import { describe, expect, it } from "vitest";
import { BrasilInterfaceCryptoError, inspect } from "../src/icpCertificate.js";

function makeChain(
  notBefore: string,
  notAfter: string,
  ku: string,
  eku: string | null,
  icpOid: string | null,
  icpVal: string | null,
): [string, string] {
  const dir = mkdtempSync(join(tmpdir(), "ts-icp-"));
  try {
    const caKey = join(dir, "ca.key");
    const caCrt = join(dir, "ca.crt");
    const leafKey = join(dir, "leaf.key");
    const leafCsr = join(dir, "leaf.csr");
    const leafCrt = join(dir, "leaf.crt");
    const extCfg = join(dir, "ext.cnf");

    execFileSync(
      "openssl",
      [
        "req",
        "-x509",
        "-newkey",
        "rsa:2048",
        "-nodes",
        "-keyout",
        caKey,
        "-out",
        caCrt,
        "-subj",
        "/CN=TEST-ONLY ICP-Brasil Root",
        "-days",
        "3650",
      ],
      { stdio: "ignore" },
    );
    execFileSync(
      "openssl",
      [
        "req",
        "-newkey",
        "rsa:2048",
        "-nodes",
        "-keyout",
        leafKey,
        "-out",
        leafCsr,
        "-subj",
        "/CN=TEST-ONLY Holder",
      ],
      { stdio: "ignore" },
    );

    const lines = [`keyUsage = critical, ${ku}`];
    if (eku) lines.push(`extendedKeyUsage = ${eku}`);
    if (icpOid && icpVal) lines.push(`subjectAltName = otherName:${icpOid};UTF8:${icpVal}`);
    writeFileSync(extCfg, `${lines.join("\n")}\n`);

    execFileSync(
      "openssl",
      [
        "x509",
        "-req",
        "-in",
        leafCsr,
        "-CA",
        caCrt,
        "-CAkey",
        caKey,
        "-CAcreateserial",
        "-out",
        leafCrt,
        "-extfile",
        extCfg,
        "-not_before",
        notBefore,
        "-not_after",
        notAfter,
      ],
      { stdio: "ignore" },
    );

    return [readFileSync(caCrt, "utf8"), readFileSync(leafCrt, "utf8")];
  } finally {
    rmSync(dir, { recursive: true, force: true });
  }
}

describe("icpCertificate.inspect", () => {
  it("inspects a valid eCPF certificate", async () => {
    const [caPem, leafPem] = makeChain(
      "20260101000000Z",
      "20280101000000Z",
      "digitalSignature",
      "clientAuth",
      "2.16.76.1.3.1",
      "010119901234567890900000000000",
    );
    const info = await inspect(leafPem, {
      rootsPem: [caPem],
      now: "2027-06-01",
      purpose: "signing",
    });
    expect(info.kind).toBe("eCPF");
    expect(info.cpf).toBe("12345678909");
    expect(info.chainValid).toBe(true);
    expect(info.status).toBe("chain_ok_revocation_unchecked");
    expect(info.revocation).toBe("not_checked");
  });

  it("handles bad cases: expired, unknown root, wrong purpose, malformed", async () => {
    const [caPem, leafPem] = makeChain(
      "20250101000000Z",
      "20260101000000Z",
      "digitalSignature",
      null,
      "2.16.76.1.3.3",
      "12345678000195",
    );
    const expired = await inspect(leafPem, { rootsPem: [caPem], now: "2026-06-01" });
    expect(expired.chainValid).toBe(false);
    expect(expired.status).toBe("invalid");
    expect(expired.failureReason).toBe("expired");

    const unknown = await inspect(leafPem, { now: "2025-06-01" });
    expect(unknown.chainValid).toBe(false);
    expect(unknown.failureReason).toBe("unknown_root");

    const wrong = await inspect(leafPem, {
      rootsPem: [caPem],
      now: "2025-06-01",
      purpose: "clientAuth",
    });
    expect(wrong.chainValid).toBe(false);
    expect(wrong.failureReason).toBe("wrong_purpose");

    await expect(inspect("not-a-pem")).rejects.toThrow(BrasilInterfaceCryptoError);
  });

  for (const file of ["hostile-chains.json", "hostile-chains-signed.json"]) {
    const path = resolve(import.meta.dirname, "../../../../spec/domains/icpCertificate", file);
    const hostile = JSON.parse(readFileSync(path, "utf8")) as {
      now: string;
      root: string;
      sets: { id: string; leaf: string; intermediates: string[] }[];
    };
    for (const set of hostile.sets) {
      for (const rootsPem of [[], [hostile.root]]) {
        it(`ends fast on hostile CAs: ${set.id}, ${rootsPem.length} own roots`, async () => {
          const info = await inspect(set.leaf, {
            intermediatesPem: set.intermediates,
            rootsPem,
            now: hostile.now,
          });
          expect(info.chainValid).toBe(false);
          expect(info.failureReason).toBe("unknown_root");
        }, 2000);
      }
    }
  }

  it("ends fast when many CAs share a key identifier and have bad signatures", async () => {
    const path = "../../../../spec/domains/icpCertificate/hostile-chains-signed.json";
    const doc = JSON.parse(readFileSync(resolve(import.meta.dirname, path), "utf8")) as {
      now: string;
      sets: { id: string; leaf: string; intermediates: string[] }[];
    };
    const set = doc.sets.find((s) => s.id === "same_key_identifier");
    if (!set) throw new Error("no such set");
    const der = Buffer.from(set.intermediates[0].replace(/-----.*-----/g, ""), "base64");
    const copies = Array.from({ length: 300 }, (_, i) => {
      der.writeUInt16BE(0x1000 + i, 15); // the serial number
      return `-----BEGIN CERTIFICATE-----\n${der.toString("base64")}\n-----END CERTIFICATE-----\n`;
    });
    const info = await inspect(set.leaf, { intermediatesPem: copies, now: doc.now });
    expect(info.failureReason).toBe("unknown_root");
  }, 2000);

  it("answers invalid_input for a certificate that only node can read", async () => {
    const dir = mkdtempSync(join(tmpdir(), "ts-icp-"));
    try {
      const out = join(dir, "cert.pem");
      // Over 10,000 ASN.1 nodes, where asn1js stops.
      const subject = `/CN=TEST-ONLY${"/CN=a".repeat(1300)}`;
      const req = [
        "req",
        "-x509",
        "-newkey",
        "ec",
        "-pkeyopt",
        "ec_paramgen_curve:P-256",
        "-nodes",
      ];
      const args = [...req, "-keyout", join(dir, "key.pem"), "-out", out, "-subj", subject];
      execFileSync("openssl", args, { stdio: "ignore" });
      const pem = readFileSync(out, "utf8");
      expect(pem.length).toBeLessThan(65_536);
      await expect(inspect(pem)).rejects.toMatchObject({ kind: "invalid_input" });
    } finally {
      rmSync(dir, { recursive: true, force: true });
    }
  });

  it("limits the size of all intermediates together, before it reads the certificate", async () => {
    const atTheLimit = Array.from({ length: 8 }, () => "x".repeat(65_536));
    await expect(inspect("not-a-pem", { intermediatesPem: atTheLimit })).rejects.toMatchObject({
      kind: "invalid_input",
    });
    await expect(
      inspect("not-a-pem", { intermediatesPem: [...atTheLimit, "x"] }),
    ).rejects.toMatchObject({
      kind: "invalid_argument",
      rule: "icpCertificate.R1",
      field: "intermediatesPem",
    });
  });

  it("handles a root over the PEM limit as a malformed one", async () => {
    const [caPem, leafPem] = makeChain(
      "20260101000000Z",
      "20280101000000Z",
      "digitalSignature",
      null,
      null,
      null,
    );
    for (const root of ["not-a-pem", caPem + "x".repeat(65_537 - caPem.length)]) {
      const info = await inspect(leafPem, { rootsPem: [caPem, root], now: "2027-06-01" });
      expect(info.failureReason).toBe("invalid_chain");
    }
  });
});
