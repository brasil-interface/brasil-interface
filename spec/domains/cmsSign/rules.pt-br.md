# Assinatura CMS Destacada (`cmsSign`)

> Catálogo (gerado, não edite): família `crypto` · `cmsSign.sign` (consenso, citado, sem contrato ainda)

## Funções

| Função | Tipo | Assinatura | Opções | Erros | Resumo |
|---|---|---|---|---|---|
| `cmsSign.sign` | `sign` | `(request: CmsSignInput) -> CmsSignature` | `hashAlgorithm?` | `invalid_input`, `invalid_argument` | Assina bytes de documento com certificado A1 PKCS#12 (`.pfx`/`.p12`), retornando assinatura CMS `SignedData` destacada em DER |

## Regras

| Regra | Enunciado | Aplica-se a | Fonte (id + localizador) | Proveniência | Estado |
|---|---|---|---|---|---|
| `cmsSign.R1` | `content` e `pfx` devem ser bytes não vazios; `pfx` não pode exceder 262.144 bytes (256 KiB) e `password` não pode exceder 1.024 bytes. Violações geram `invalid_input` ou `invalid_argument`. | sign | DEC-600 | convention | n/a |
| `cmsSign.R2` | Contêineres PKCS#12 legados (RC2-40/3DES/SHA-1) são aceitos nativamente em Go, Java, Python e C#; em plataformas sem RC2/3DES (TypeScript WebCrypto, e Ruby/Rust no OpenSSL 3 sem o provedor legado), falham fechado com `invalid_input` indicando como reexportar. Senha incorreta ou `.pfx` malformado gera `invalid_input` sem nunca incluir `password`, bytes do `.pfx` ou chave privada na mensagem de erro. | sign | RFC 7292 / DEC-600 | official | cited |
| `cmsSign.R3` | Chaves de assinatura mais fracas que RSA-2048 são rejeitadas com `invalid_input`. | sign | `iti-doc-icp-04`, DEC-600 | official | read |
| `cmsSign.R4` | `hashAlgorithm` aceita `"SHA-256"` (padrão), `"SHA-384"` ou `"SHA-512"`; hashes fracos (`MD5`, `SHA-1`) ou valores desconhecidos geram `invalid_argument`. | sign | RFC 5652 / DEC-600 | official | cited |
| `cmsSign.R5` | A saída é um CMS `ContentInfo` (`id-signedData`) destacado em DER contendo o certificado do assinante e certificados da cadeia presentes no `.pfx`, com `format: "cms_detached_der"`, `hashAlgorithm`, `signerSubject` no formato RFC 4514 (ordem reversa de RDNs, nomes curtos padrão `CN`/`OU`/`O`/`L`/`ST`/`C` ou OID pontuado para atributos desconhecidos, separados por `,` e `+` em RDNs multivalorados, escapando `\`, `,`, `+`, `"`, `<`, `>`, `;`, `#`/espaço inicial e espaço final) e `signerSerialNumber` em hex minúsculo. | sign | RFC 5652 / RFC 4514 | official | cited |
| `cmsSign.R6` | `cmsSign.sign` não verifica datas de validade (`notBefore`/`notAfter`) nem revogação do certificado; chamadores que precisem validar validade ou cadeia antes de assinar devem chamar `icpCertificate.inspect` primeiro. | sign | DEC-600 | convention | n/a |
