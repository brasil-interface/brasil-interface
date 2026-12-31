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
| `cmsSign.R2` | Old PKCS#12 files (RC2-40 or 3DES with SHA-1) are accepted in Go, Java, Python, C#, Ruby and Rust. Ruby and Rust need OpenSSL 3 or newer; for RC2 they load its `legacy` provider for that one file and unload it after. When that provider is not installed, and always in TypeScript (WebCrypto has no RC2 and no 3DES), the file is refused with `invalid_input` and a message that names the old format and the command that converts it. A wrong password or a malformed `.pfx` raises `invalid_input` with a different message. No message ever includes `password`, `pfx` bytes or private key material. | sign | RFC 7292 / DEC-600 | official | cited |
| `cmsSign.R3` | Signing keys weaker than RSA-2048 are rejected with `invalid_input`. | sign | `iti-doc-icp-04`, DEC-600 | official | read |
| `cmsSign.R4` | `hashAlgorithm` accepts `"SHA-256"` (default), `"SHA-384"`, or `"SHA-512"`; weak hashes (`MD5`, `SHA-1`) or unknown values raise `invalid_argument`. | sign | RFC 5652 / DEC-600 | official | cited |
| `cmsSign.R5` | Output is a detached DER-encoded CMS `ContentInfo` (`id-signedData`) embedding the signer certificate and any CA chain certificates from the `.pfx`, with `format: "cms_detached_der"`, `hashAlgorithm`, `signerSubject` and lowercase hex `signerSerialNumber` without leading zeros. `signerSubject` is the RFC 4514 string of the subject: RDNs from last to first, joined with `,`; the attributes of a multi-valued RDN in certificate order, joined with `+`. Attribute names are `CN`, `L`, `ST`, `O`, `OU`, `C`, `STREET`, `DC` and `UID`; any other attribute is its dotted OID with the value as `#` and the lowercase hex of its DER, e.g. `2.5.4.5=#1306544553542d31`. A value of a named attribute that is not a valid UTF8String, PrintableString or IA5String is written in the same hex form. In a text value, `\`, `,`, `+`, `"`, `<`, `>`, `;`, a leading space or `#` and a trailing space get a `\` before them, NUL is `\00`, and other characters stay as they are. | sign | RFC 5652 / RFC 4514 | official | cited |
| `cmsSign.R6` | `cmsSign.sign` does not check certificate validity dates (`notBefore`/`notAfter`) or revocation; callers requiring pre-sign validity or chain checks should call `icpCertificate.inspect` first. | sign | DEC-600 | convention | n/a |
