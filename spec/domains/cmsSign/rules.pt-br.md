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
| `cmsSign.R2` | Arquivos PKCS#12 antigos (RC2-40 ou 3DES com SHA-1) são aceitos em Go, Java, Python, C#, Ruby e Rust. Ruby e Rust exigem OpenSSL 3 ou mais novo; para RC2, carregam o provider `legacy` dele só para aquele arquivo e o descarregam em seguida. Quando esse provider não está instalado, e sempre em TypeScript (o WebCrypto não tem RC2 nem 3DES), o arquivo é recusado com `invalid_input` e uma mensagem que cita o formato antigo e o comando que o converte. Senha errada ou `.pfx` malformado gera `invalid_input` com outra mensagem. Nenhuma mensagem inclui `password`, bytes do `pfx` ou material da chave privada. | sign | RFC 7292 / DEC-600 | official | cited |
| `cmsSign.R3` | Chaves de assinatura mais fracas que RSA-2048 são rejeitadas com `invalid_input`. | sign | `iti-doc-icp-04`, DEC-600 | official | read |
| `cmsSign.R4` | `hashAlgorithm` aceita `"SHA-256"` (padrão), `"SHA-384"` ou `"SHA-512"`; hashes fracos (`MD5`, `SHA-1`) ou valores desconhecidos geram `invalid_argument`. | sign | RFC 5652 / DEC-600 | official | cited |
| `cmsSign.R5` | A saída é um CMS `ContentInfo` (`id-signedData`) destacado, em DER, com o certificado do assinante e os certificados da cadeia presentes no `.pfx`, mais `format: "cms_detached_der"`, `hashAlgorithm`, `signerSubject` e `signerSerialNumber` em hexadecimal minúsculo sem zeros à esquerda. `signerSubject` é o texto RFC 4514 do titular: RDNs do último para o primeiro, unidos por `,`; atributos de um RDN com vários valores na ordem do certificado, unidos por `+`. Os nomes de atributo são `CN`, `L`, `ST`, `O`, `OU`, `C`, `STREET`, `DC` e `UID`; qualquer outro atributo é o OID com pontos e o valor como `#` e o hexadecimal minúsculo do seu DER, p. ex. `2.5.4.5=#1306544553542d31`. O valor de um atributo com nome que não seja um UTF8String, PrintableString ou IA5String válido usa a mesma forma hexadecimal. Num valor de texto, `\`, `,`, `+`, `"`, `<`, `>`, `;`, espaço ou `#` no início e espaço no fim recebem `\` antes, NUL vira `\00`, e os demais caracteres ficam como estão. | sign | RFC 5652 / RFC 4514 | official | cited |
| `cmsSign.R6` | `cmsSign.sign` não verifica datas de validade (`notBefore`/`notAfter`) nem revogação do certificado; chamadores que precisem validar validade ou cadeia antes de assinar devem chamar `icpCertificate.inspect` primeiro. | sign | DEC-600 | convention | n/a |
