# Detached CMS Signing (`cmsSign`)

> Catalog (generated, do not edit): family `crypto` · `cmsSign.sign` (consensus, cited, no contract yet)

## Functions

| Function | Kind | Signature | Options | Errors | Summary |
|---|---|---|---|---|---|
| `cmsSign.sign` | `sign` | `(request: CmsSignInput) -> CmsSignature` | `hashAlgorithm?` | `invalid_input`, `invalid_argument` | Signs document bytes with an A1 PKCS#12 (`.pfx`/`.p12`) certificate, returning a detached DER CMS `SignedData` signature |

## Rules

| Rule id | Statement | Applies to | Source (id + locator) | Provenance | Status |
|---|---|---|---|---|---|
| `cmsSign.R1` | `content` and `pfx` must be non-empty bytes; `pfx` must not exceed 262,144 bytes (256 KiB) and `password` must not exceed 1,024 bytes. Violations raise `invalid_input` or `invalid_argument`. | sign | DEC-600 | convention | n/a |
| `cmsSign.R2` | Legacy PKCS#12 containers (RC2-40/3DES/SHA-1) are accepted natively in Go, Java, Python, and C#; on platforms without RC2/3DES (TypeScript WebCrypto, and Ruby/Rust on OpenSSL 3 without the legacy provider), legacy containers fail closed with `invalid_input` explaining how to re-export. Wrong password or malformed `.pfx` raises `invalid_input` without ever including `password`, `pfx` bytes, or private key material in the error message. | sign | RFC 7292 / DEC-600 | official | cited |
| `cmsSign.R3` | Signing keys weaker than RSA-2048 are rejected with `invalid_input`. | sign | `iti-doc-icp-04`, DEC-600 | official | read |
| `cmsSign.R4` | `hashAlgorithm` accepts `"SHA-256"` (default), `"SHA-384"`, or `"SHA-512"`; weak hashes (`MD5`, `SHA-1`) or unknown values raise `invalid_argument`. | sign | RFC 5652 / DEC-600 | official | cited |
| `cmsSign.R5` | Output is a detached DER-encoded CMS `ContentInfo` (`id-signedData`) embedding the signer certificate and any CA chain certificates from the `.pfx`, with `format: "cms_detached_der"`, `hashAlgorithm`, `signerSubject` formatted per RFC 4514 (reverse RDN order, standard short names `CN`/`OU`/`O`/`L`/`ST`/`C` or dotted OID for unknown attributes, `,`-joined with `+` for multi-valued RDNs, escaping `\`, `,`, `+`, `"`, `<`, `>`, `;`, leading `#`/space, and trailing space), and lowercase hex `signerSerialNumber`. | sign | RFC 5652 / RFC 4514 | official | cited |
| `cmsSign.R6` | `cmsSign.sign` does not check certificate validity dates (`notBefore`/`notAfter`) or revocation; callers requiring pre-sign validity or chain checks should call `icpCertificate.inspect` first. | sign | DEC-600 | convention | n/a |
