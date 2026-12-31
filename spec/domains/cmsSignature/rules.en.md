# Checking a CMS signature (`cmsSignature`)

> Says if a document is the one that was signed, and who signed it, from a detached CMS signature (`.p7s`), as `cmsSign.sign` makes. Offline. It never says "valid": each result lists what was not checked. Nobody checked if a certificate was revoked (cancelled).

## Functions

| Function | Kind | Signature | Options | Errors | Summary |
|---|---|---|---|---|---|
| `cmsSignature.inspect` | `inspect` | `(request: { content, signature }, options?) -> CmsSignatureInfo` | `intermediatesPem?`, `rootsPem?`, `now?` | `invalid_input`, `invalid_argument` | Checks a detached CMS signature against the document, and each signer's certificate against the ICP-Brasil roots |

## Result

| Field | Value |
|---|---|
| `status` | `signatures_ok_revocation_unchecked` when every signer passes, else `failed` |
| `checkedAt` | The `now` that was used, in UTC, `YYYY-MM-DDTHH:MM:SSZ` (a `now` given as `YYYY-MM-DD` is its first second) |
| `signers` | One record for each signer, in the order of the file, at least one |

| Field of a signer | Value |
|---|---|
| `status` | `signature_ok_revocation_unchecked` or `failed` |
| `failureReason` | Null, or the first of the reasons of R5 |
| `certificateFailure` | The `failureReason` of `icpCertificate.inspect` when `failureReason` is `certificate_not_accepted`, else null |
| `certificate` | The record of `icpCertificate.inspect` when the signer passes, else null |
| `claimedSigningTime` | The time the signer wrote, in UTC, `YYYY-MM-DDTHH:MM:SSZ`, or null (R7) |
| `hashAlgorithm` | `SHA-256`, `SHA-384` or `SHA-512` when the signer passes, else null |
| `notChecked` | What the caller must not take as checked (R8) |

## Rules

| Rule id | Statement | Applies to | Source (id + locator) | Provenance | Status |
|---|---|---|---|---|---|
| `cmsSignature.R1` | `content` and `signature` are bytes, not empty. `signature` has at most 1,048,576 bytes and is one CMS `ContentInfo` of type `id-signedData`, with nothing after it. Anything else, PEM text included, raises `invalid_input`. An implementation may refuse a BER form that its library does not read, also with `invalid_input`; it always reads DER. | inspect | RFC 5652 3 and 5.1; DEC-604 | official | cited |
| `cmsSignature.R2` | The signature is detached and its content type is `id-data`. A file with the content inside raises `invalid_input`: the caller could look at one document while the other was checked. A file with no signer, with more than 16 signers or with more than 64 certificates raises `invalid_input`. So does a file where two signers have the same signature value, whatever certificate each names: a copy that anyone can make of one signature. Attribute certificates and revocation lists in the file are not read. | inspect | RFC 5652 5.2; DEC-604 | official | cited |
| `cmsSignature.R3` | A signer without signed attributes, or with an empty set of them, fails with `no_signed_attributes`. With them, `contentType` and `messageDigest` each come once, with one value, and `contentType` is `id-data`; else it fails with `malformed_signed_attributes`. So it does when `signingTime` or `signingCertificateV2` comes twice or with a number of values other than one, and when `signingTime` is not a UTC time to the second (`YYMMDDHHMMSSZ` or `YYYYMMDDHHMMSSZ`). A signed `countersignature` fails in the same way, and so does a signed `CMSAlgorithmProtection` that comes twice or names other algorithms than the signer (only the OIDs are compared). A library that refuses the whole file for an impossible date there raises `invalid_input`. | inspect | RFC 5652 5.3 and 11; `draft-ietf-lamps-cms-euf-cma-signeddata`; DEC-604 | official | cited |
| `cmsSignature.R4` | The hash is SHA-256, SHA-384 or SHA-512 and the signature is RSA PKCS #1 v1.5, with a key of 2,048 to 8,192 bits, the sizes of `icpCertificate.R3`. A signature OID that names a hash names the same one. MD5 and SHA-1, as the hash or in the signature OID, whatever its key type, fail with `weak_algorithm`. Any other algorithm, RSA-PSS and a key marked as only for it included, and any other key type or size fail with `unsupported_algorithm`. An algorithm that is not read is never reported as a changed document. | inspect | RFC 5652 / DEC-600 | official | cited |
| `cmsSignature.R5` | Each signer is checked in this order, and the first failure is its `failureReason`: `no_signed_attributes`; `malformed_signed_attributes`; `weak_algorithm`; `unsupported_algorithm`; `signer_certificate_missing` (no certificate in the file is the one the signer names) or `signer_certificate_ambiguous` (two are that differ in any byte, whatever the library calls equal); `unsupported_algorithm` again, for the key of that certificate; `content_mismatch` (the hash of `content` is not `messageDigest`: the document changed, or the signature is of another one); `signature_mismatch`; `signer_certificate_mismatch` (R6); `certificate_not_accepted`. A signer names its certificate by issuer and serial number, or by the subject key identifier extension of the certificate; a certificate without the extension is not found by a computed one. The library of the platform checks the signature: no code of ours does the RSA or rebuilds the signed bytes. Unsigned attributes are never read and change no result: the library gets the signer without them, since anyone can add or change them. Only a library that refuses the whole file for an impossible date in one raises `invalid_input`, as in R3. Two names of an issuer are equal when the library says so: the key of the certificate is what proves the signer. The signature is checked over the DER of the signed attributes. The version numbers, the `digestAlgorithms` list and the parameters of an algorithm are not checked. The library gets the key of the certificate, or its own check of the dates is off: some check them at the claimed time (R7). | inspect | RFC 5652 5.4 and 5.6; DEC-604 | official | cited |
| `cmsSignature.R6` | When the signer has `signingCertificateV2`, the hash of its first `ESSCertIDv2` is the hash of the signer's certificate, else, or when the attribute cannot be read, it fails with `signer_certificate_mismatch`. The issuer and serial number in it, the certificates after the first and the policies are not compared. A hash there that is not SHA-256, SHA-384 or SHA-512 fails with `unsupported_algorithm` at this step. | inspect | RFC 5035 3 and 5.4 | official | cited |
| `cmsSignature.R7` | The certificate goes through `icpCertificate.inspect` with `purpose` `signing`, the same `now` and `rootsPem`, and as intermediates those of `intermediatesPem` and the other certificates of the file. Nothing in the file is a root. **The certificate whose key checked the signature is, byte by byte, the one given to `icpCertificate.inspect` and the one in the result:** it is chosen once, and never looked up again by name, serial number or key identifier. When that function cannot read it, the signer fails with `certificate_not_accepted` and `invalid_chain`. `intermediatesPem` over a limit of `icpCertificate.R1` raises `invalid_argument`. When only the certificates of the file take the intermediates over it, the signer fails with `certificate_not_accepted` and `unknown_root`: a stranger chose them, so they never raise an error about the options, and none is left out to make the rest fit. `icpCertificate.R5` says what `signing` refuses. Besides that, an extended key usage with none of `clientAuth` and `emailProtection`, or with `codeSigning`, `timeStamping` or `OCSPSigning`, fails with `wrong_purpose`: DOC-ICP-04 gives the first two to the certificates of people, and the others to code, time stamps and OCSP. A certificate without the extension passes this check. An entry of `rootsPem` that is not a PEM certificate raises `invalid_argument`; an intermediate that cannot be read is ignored. `now` is the present time when the caller gives none. **A certificate that expired before `now` fails, also when the signer claims an earlier time:** `claimedSigningTime` comes from the signer's own clock and proves nothing. It is given only when the content and the signature match, and no check uses it. A caller that has its own proof of when it had the file, such as its record of the upload, gives that day as `now`. `now` is a day, so a certificate that ends or begins during that day can be up to one day off. `expired` does not say that the rest of the chain is good: a certificate that someone made can be expired too. | inspect | RFC 5652 11.3; DEC-600, DEC-604 | convention | n/a |
| `cmsSignature.R8` | `notChecked` always has `revocation` and `signing_time`. It has `certificate_binding` when there is no `signingCertificateV2`, `signature_policy` when the signer names a policy (`id-aa-ets-sigPolicyId`), `other_signed_attributes` when there is a signed attribute that these rules do not name, which can change what the signature means (a proof of receipt, for example), and `unsigned_attributes` when there are unsigned ones, such as a time stamp or a countersignature. The order is the one of this rule. | inspect | DEC-604 | convention | n/a |
| `cmsSignature.R9` | `status` of the whole is `signatures_ok_revocation_unchecked` only when every signer passes. No result is called "valid". The certificate record has the `chainValid` of `icpCertificate.inspect`, which speaks only of the chain: nobody checked if the certificate was revoked. A check that fails is a result, not an error; errors are for a file or argument that cannot be read. | inspect | DEC-600, DEC-604 | convention | n/a |
| `cmsSignature.R10` | No network call is made, whatever address the certificates have. A platform setting that makes its own library fetch certificates (in Java, `com.sun.security.enableAIAcaIssuers`) is off by default, and turning it on is up to who runs the program. Errors and results carry no part of `content`. | inspect | DEC-600 | convention | n/a |

## Threat model

What must hold: a document, a name or a CPF is never shown as signed when it is not. The attacker controls the whole signature file, and may control the document.

| Attack | What stops it |
|---|---|
| Change the document after it was signed | `messageDigest` against the hash of `content` (R5) |
| Take a real signature to another document | The same, and the signature over the attributes (R5) |
| Remove the signed attributes and give their bytes as the document | A signer without signed attributes always fails (R3) |
| Make a certificate with someone's name and CPF | The chain to the ICP-Brasil roots; no name or CPF is given before all checks pass (R5, R7) |
| Put a false root in the file | Certificates of the file are never roots (R7) |
| Name a real certificate next to another key's signature | The signature is checked with the key of that certificate (R5) |
| Put a forged certificate in the file, with the issuer and serial number or the key identifier of a genuine one | Two that the signer names are ambiguous (R5); the one whose key checked the signature is the one that is checked and shown (R7) |
| Fill the file with certificates, to cause an error or skip a check | The signer fails (R7) |
| Change the certificate for another one of the same key | `signingCertificateV2` when there is one; else `notChecked` says `certificate_binding` (R6, R8) |
| Add a signer that fails, or hide one | Every signer passes or the whole fails; each has its own record (R9) |
| Copy one signature, to look like two | The same signature twice is refused (R2). **One person can still sign twice,** also with two certificates: a caller that needs two people compares the CPFs, and never counts `signers` |
| Get the signer's key to sign chosen bytes that are the attributes of another document | **Not stopped,** and it cannot be seen in the file. A key must never sign raw bytes that someone else chose |
| Sign with the certificate of a website or of a CA | The extended key usage and the CA mark (R7). The certificate of a device can have the same usage as one of a person |
| Say in a signed attribute that it is only a receipt or a draft | `notChecked` says `other_signed_attributes` (R8) |
| Add an unsigned attribute, to make a good file fail | Unsigned attributes are never read (R5) |
| Many CA certificates that can chain to each other | At most three CA certificates between the signer and the root (`icpCertificate.R3`) |
| Remove one of several signers | **Not stopped.** Each signature is on its own. The caller compares `signers` with the people it expects |
| Sign with a stolen key after the certificate was revoked | **Not stopped.** `notChecked` says `revocation` |
| Sign with an expired certificate and write an old time | The certificate is checked on the day of `now`, never at the claimed time (R7) |
| Use a weak hash or a short key | R4 |
| Put the document inside the file, so that two are in play | Refused (R2) |
| A huge or deep file, thousands of signers | The limits of R1 and R2 |
| Make the library call an address in a certificate | No network call (R10) |

## Example

A contract signed in 2024 with a certificate that ended in 2025, checked in 2026: `status` is `failed`, `failureReason` is `certificate_not_accepted` and `certificateFailure` is `expired`. The document did not change and the signature is of the key of that certificate, but nothing here proves that it was made before 2025. If your system stored the file on 2024-05-10, call it again with `now` `2024-05-10`.
