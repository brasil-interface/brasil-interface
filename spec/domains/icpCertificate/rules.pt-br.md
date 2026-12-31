# Certificado ICP-Brasil (`icpCertificate`)

> Catálogo (gerado, não editar): família `crypto` · `icpCertificate.inspect` (consensus, cited, ainda sem contrato)

## Funções

| Função | Tipo | Assinatura | Opções | Erros | Resumo |
|---|---|---|---|---|---|
| `icpCertificate.inspect` | `inspect` | `(certPem: string, options?) -> IcpCertificateInfo` | `intermediatesPem?`, `rootsPem?`, `now?`, `purpose?` | `invalid_input`, `invalid_argument` | Lê um certificado X.509 PEM, extrai CPF/CNPJ dos OIDs ICP-Brasil e valida a cadeia offline contra as raízes v5/v12 |

## Regras

| Id | Regra | Aplica-se a | Fonte (id + local) | Proveniência | Status |
|---|---|---|---|---|---|
| `icpCertificate.R1` | A entrada deve ser um certificado X.509 codificado em PEM válido; entradas malformadas levantam `invalid_input`. Um texto de mais de 65.536 caracteres também gera `invalid_input`. Um item de `intermediatesPem` malformado ou desse tamanho é ignorado. | inspect | RFC 5280 | official | cited |
| `icpCertificate.R2` | CPF e CNPJ são lidos exclusivamente dos OIDs `otherName` da extensão SAN (`2.16.76.1.3.1` ou `2.16.76.1.3.4` posições 8..19 para CPF, com precedência de `1.3.1` seja qual for a ordem em que vêm; `2.16.76.1.3.3` para CNPJ numérico ou alfanumérico de 14 caracteres), nunca do `CN` do Subject. O valor é um `OCTET STRING`, `PrintableString`, `UTF8String` ou `IA5String`, com dígitos ASCII; um de outro tipo é pulado, e nunca gera um erro inesperado. | inspect | `iti-doc-icp-04`, `iti-doc-icp-04-01` | official | read |
| `icpCertificate.R3` | A validação de cadeia usa RFC 5280 contra as raízes ICP-Brasil v5 e v12 (`DEC-600`, excluindo v6 Ed448, v7 curva não padrão, v10 SSL e v11 assinatura de código conforme repositório AC-Raiz ITI), rejeitando algoritmos fracos (MD2/MD5/SHA-1 em não-raízes, RSA < 2048 em toda a cadeia) e certificados fora da janela de validade. **A cadeia que passa começa com o certificado dado e termina com uma raiz configurada, os dois comparados byte a byte,** diga a biblioteca o que disser: uma biblioteca pode conferir outro certificado da lista, ou tomar uma cópia do nome e da chave de uma raiz pela raiz. Uma AC com `pathLenConstraint` fica presa a ele. Um certificado vencido de uma AC não esconde um atual da mesma AC. Uma cadeia tem no máximo três certificados de AC entre o certificado e a raiz; senão, falha com `unknown_root`: sem um limite, algumas dezenas de certificados de AC inventados em `intermediatesPem` podem usar todo o tempo e a memória. O limite é nosso; as cadeias conhecidas da ICP-Brasil têm no máximo dois. O trabalho da busca também tem um limite, então uma cadeia boa no meio de muitos certificados de AC inventados, ou ao lado de um caminho mais longo, pode não ser achada: isso é uma falha, nunca uma aprovação. Uma cadeia com mais de um defeito pode dar o motivo de qualquer um deles. Quando uma AC da cadeia tem o nome da raiz e outra chave, `invalid_chain` e `unknown_root` estão os dois certos. | inspect | `iti-doc-icp-04`, DEC-600 | official | read |
| `icpCertificate.R4` | A verificação offline nunca faz chamadas de rede e nunca retorna `status: "valid"`: quando a cadeia passa sem revogação, retorna `status: "chain_ok_revocation_unchecked"` e `revocation: "not_checked"`. | inspect | DEC-600 | convention | n/a |
| `icpCertificate.R5` | A opção `purpose` aceita `"any"`, `"signing"` (`digitalSignature` ou `contentCommitment`) ou `"clientAuth"` (`digitalSignature` + EKU `clientAuth`); qualquer outro valor levanta `invalid_argument`. | inspect | RFC 5280 / DEC-600 | official | cited |
