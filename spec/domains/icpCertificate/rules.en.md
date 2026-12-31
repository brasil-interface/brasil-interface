# ICP-Brasil Certificate (`icpCertificate`)

> Catalog (generated, do not edit): family `crypto` · `icpCertificate.inspect` (consensus, cited, no contract yet)

## Functions

| Function | Kind | Signature | Options | Errors | Summary |
|---|---|---|---|---|---|
| `icpCertificate.inspect` | `inspect` | `(certPem: string, options?) -> IcpCertificateInfo` | `intermediatesPem?`, `rootsPem?`, `now?`, `purpose?` | `invalid_input`, `invalid_argument` | Reads a PEM X.509 certificate, extracts CPF/CNPJ from ICP-Brasil OIDs and validates the chain offline against v5/v12 roots |

## Rules

| Rule id | Statement | Applies to | Source (id + locator) | Provenance | Status |
|---|---|---|---|---|---|
| `icpCertificate.R1` | Input must be a valid PEM-encoded X.509 certificate; malformed input raises `invalid_input`, and so does a text of more than 65,536 characters. An entry of `intermediatesPem` that is malformed or that long is ignored. | inspect | RFC 5280 | official | cited |
| `icpCertificate.R2` | CPF and CNPJ are read exclusively from SAN `otherName` OIDs (`2.16.76.1.3.1` or `2.16.76.1.3.4` positions 8..19 for CPF, `1.3.1` taking precedence in whatever order they come; `2.16.76.1.3.3` for 14-char numeric or alphanumeric CNPJ), never from Subject `CN`. The value is an `OCTET STRING`, `PrintableString`, `UTF8String` or `IA5String`, with ASCII digits; one of another type is skipped, and never raises an unexpected error. | inspect | `iti-doc-icp-04`, `iti-doc-icp-04-01` | official | read |
| `icpCertificate.R3` | Chain validation runs RFC 5280 against ICP-Brasil v5 and v12 roots (`DEC-600`, excluding v6 Ed448, v7 non-standard curve, v10 SSL and v11 code signing per ITI AC-Raiz repository), rejecting weak algorithms (MD2/MD5/SHA-1 on non-roots, RSA < 2048 on full chain) and out-of-window certificates. **The chain that passes starts with the given certificate and ends with a configured root, both compared byte by byte,** whatever the library says: a library can check another certificate of the list, or take a copy of a root's name and key for the root. A CA with a `pathLenConstraint` is held to it. An expired certificate of a CA does not hide a current one of the same CA. A chain has at most three CA certificates between the certificate and the root, else it fails with `unknown_root`: without a limit, a few dozen made-up CA certificates in `intermediatesPem` can use all the time and memory. The limit is ours; the known ICP-Brasil chains have at most two. The work of the search has a limit too, so a good chain among many made-up CA certificates, or next to a longer route, may not be found: that is a failure, never a pass. A chain with more than one fault may give the reason of any of them. When a CA in the chain has the name of the root and another key, `invalid_chain` and `unknown_root` are both right. | inspect | `iti-doc-icp-04`, DEC-600 | official | read |
| `icpCertificate.R4` | Offline checks never make network calls and never return `status: "valid"`: a passing chain returns `status: "chain_ok_revocation_unchecked"` and `revocation: "not_checked"`. | inspect | DEC-600 | convention | n/a |
| `icpCertificate.R5` | `purpose` accepts `"any"`, `"signing"` (`digitalSignature` or `contentCommitment`), or `"clientAuth"` (`digitalSignature` + EKU `clientAuth`); any other value raises `invalid_argument`. | inspect | RFC 5280 / DEC-600 | official | cited |
