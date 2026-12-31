# Conferência de assinatura CMS (`cmsSignature`)

> Diz se um documento é o que foi assinado, e quem assinou, a partir de uma assinatura CMS separada (`.p7s`), como a que `cmsSign.sign` faz. Offline. Nunca diz "válido": cada resultado lista o que não foi conferido. Ninguém conferiu se um certificado foi revogado (cancelado).

## Funções

| Função | Tipo | Assinatura | Opções | Erros | Resumo |
|---|---|---|---|---|---|
| `cmsSignature.inspect` | `inspect` | `(request: { content, signature }, options?) -> CmsSignatureInfo` | `intermediatesPem?`, `rootsPem?`, `now?` | `invalid_input`, `invalid_argument` | Confere uma assinatura CMS separada com o documento, e o certificado de cada signatário com as raízes da ICP-Brasil |

## Resultado

| Campo | Valor |
|---|---|
| `status` | `signatures_ok_revocation_unchecked` quando todos os signatários passam; senão, `failed` |
| `checkedAt` | O `now` que foi usado, em UTC, `YYYY-MM-DDTHH:MM:SSZ` (um `now` dado como `YYYY-MM-DD` é o primeiro segundo do dia) |
| `signers` | Um registro para cada signatário, na ordem do arquivo, pelo menos um |

| Campo de um signatário | Valor |
|---|---|
| `status` | `signature_ok_revocation_unchecked` ou `failed` |
| `failureReason` | Nulo, ou o primeiro dos motivos de R5 |
| `certificateFailure` | O `failureReason` de `icpCertificate.inspect` quando `failureReason` é `certificate_not_accepted`; senão, nulo |
| `certificate` | O registro de `icpCertificate.inspect` quando o signatário passa; senão, nulo |
| `claimedSigningTime` | A hora que o signatário escreveu, em UTC, `YYYY-MM-DDTHH:MM:SSZ`, ou nulo (R7) |
| `hashAlgorithm` | `SHA-256`, `SHA-384` ou `SHA-512` quando o signatário passa; senão, nulo |
| `notChecked` | O que quem chama não pode dar por conferido (R8) |

## Regras

| Rule id | Statement | Applies to | Source (id + locator) | Provenance | Status |
|---|---|---|---|---|---|
| `cmsSignature.R1` | `content` e `signature` são bytes, não vazios. `signature` tem no máximo 1.048.576 bytes e é um só `ContentInfo` CMS do tipo `id-signedData`, sem nada depois. Qualquer outra coisa, inclusive texto PEM, gera `invalid_input`. Uma implementação pode recusar uma forma BER que a sua biblioteca não lê, também com `invalid_input`; DER é sempre lido. | inspect | RFC 5652 3 and 5.1; DEC-604 | official | cited |
| `cmsSignature.R2` | A assinatura é separada e o tipo do conteúdo é `id-data`. Um arquivo com o conteúdo dentro gera `invalid_input`: quem chama poderia olhar um documento enquanto o outro foi conferido. Um arquivo sem signatário, com mais de 16 signatários ou com mais de 64 certificados gera `invalid_input`. O mesmo vale para um arquivo em que dois signatários têm o mesmo valor de assinatura, seja qual for o certificado que cada um diz: uma cópia que qualquer um faz de uma só assinatura. Certificados de atributo e listas de revogação no arquivo não são lidos. | inspect | RFC 5652 5.2; DEC-604 | official | cited |
| `cmsSignature.R3` | Um signatário sem atributos assinados, ou com um conjunto vazio deles, falha com `no_signed_attributes`. Com eles, `contentType` e `messageDigest` vêm uma vez cada, com um valor, e `contentType` é `id-data`; senão, falha com `malformed_signed_attributes`. O mesmo vale quando `signingTime` ou `signingCertificateV2` vem duas vezes ou com um número de valores diferente de um, e quando `signingTime` não é uma hora UTC até o segundo (`YYMMDDHHMMSSZ` ou `YYYYMMDDHHMMSSZ`). Um `countersignature` assinado falha do mesmo jeito, assim como um `CMSAlgorithmProtection` assinado que vem duas vezes ou diz outros algoritmos que não os do signatário (só os OIDs são comparados). Uma biblioteca que recusa o arquivo todo por uma data impossível ali gera `invalid_input`. | inspect | RFC 5652 5.3 and 11; `draft-ietf-lamps-cms-euf-cma-signeddata`; DEC-604 | official | cited |
| `cmsSignature.R4` | O hash é SHA-256, SHA-384 ou SHA-512 e a assinatura é RSA PKCS #1 v1.5, com chave de 2.048 a 8.192 bits, os tamanhos da `icpCertificate.R3`. Um OID de assinatura que diz um hash diz o mesmo. MD5 e SHA-1, como hash ou no OID de assinatura, seja qual for o tipo de chave dele, falham com `weak_algorithm`. Qualquer outro algoritmo, inclusive RSA-PSS e uma chave marcada só para ele, e qualquer outro tipo ou tamanho de chave falham com `unsupported_algorithm`. Um algoritmo que não é lido nunca é informado como documento alterado. | inspect | RFC 5652 / DEC-600 | official | cited |
| `cmsSignature.R5` | Cada signatário é conferido nesta ordem, e a primeira falha é o seu `failureReason`: `no_signed_attributes`; `malformed_signed_attributes`; `weak_algorithm`; `unsupported_algorithm`; `signer_certificate_missing` (nenhum certificado do arquivo é o que o signatário diz) ou `signer_certificate_ambiguous` (dois que diferem em algum byte são, mesmo que a biblioteca diga que são iguais); `unsupported_algorithm` de novo, para a chave desse certificado; `content_mismatch` (o hash de `content` não é o `messageDigest`: o documento mudou, ou a assinatura é de outro); `signature_mismatch`; `signer_certificate_mismatch` (R6); `certificate_not_accepted`. Um signatário diz o seu certificado pelo emissor e número de série, ou pela extensão subject key identifier do certificado; um certificado sem a extensão não é achado por um valor calculado. A biblioteca da plataforma confere a assinatura: nenhum código nosso faz o RSA nem remonta os bytes assinados. Atributos não assinados nunca são lidos e não mudam nenhum resultado: a biblioteca recebe o signatário sem eles, já que qualquer um pode pôr ou mudar esses atributos. Só uma biblioteca que recusa o arquivo todo por uma data impossível em um deles gera `invalid_input`, como na R3. Dois nomes de emissor são iguais quando a biblioteca diz que são: o que prova o signatário é a chave do certificado. A assinatura é conferida sobre o DER dos atributos assinados. Os números de versão, a lista `digestAlgorithms` e os parâmetros de um algoritmo não são conferidos. A biblioteca recebe a chave do certificado, ou a conferência de datas dela fica desligada: algumas conferem as datas na hora declarada (R7). | inspect | RFC 5652 5.4 and 5.6; DEC-604 | official | cited |
| `cmsSignature.R6` | Quando o signatário tem `signingCertificateV2`, o hash do primeiro `ESSCertIDv2` é o hash do certificado dele; senão, ou quando o atributo não pode ser lido, falha com `signer_certificate_mismatch`. O emissor e o número de série nele, os certificados depois do primeiro e as políticas não são comparados. Um hash ali que não é SHA-256, SHA-384 ou SHA-512 falha com `unsupported_algorithm` neste passo. | inspect | RFC 5035 3 and 5.4 | official | cited |
| `cmsSignature.R7` | O certificado passa por `icpCertificate.inspect` com `purpose` `signing`, os mesmos `now` e `rootsPem`, e como intermediários os de `intermediatesPem` e os outros certificados do arquivo. Nada do arquivo é raiz. **O certificado cuja chave conferiu a assinatura é, byte a byte, o que é dado a `icpCertificate.inspect` e o que aparece no resultado:** ele é escolhido uma vez, e nunca é procurado de novo por nome, número de série ou key identifier. Quando essa função não consegue ler o certificado, o signatário falha com `certificate_not_accepted` e `invalid_chain`. `intermediatesPem` acima de um limite da `icpCertificate.R1` gera `invalid_argument`. Quando só os certificados do arquivo fazem os intermediários passarem do limite, o signatário falha com `certificate_not_accepted` e `unknown_root`: foi um estranho que escolheu esses certificados, então eles nunca geram um erro sobre as opções, e nenhum fica de fora para o resto caber. A `icpCertificate.R5` diz o que `signing` recusa. Além disso, um extended key usage sem `clientAuth` nem `emailProtection`, ou com `codeSigning`, `timeStamping` ou `OCSPSigning`, falha com `wrong_purpose`: o DOC-ICP-04 dá os dois primeiros aos certificados de pessoas, e os outros a código, carimbo do tempo e OCSP. Um certificado sem a extensão passa nesta conferência. Um item de `rootsPem` que não é um certificado PEM gera `invalid_argument`; um intermediário que não pode ser lido é ignorado. `now` é a hora atual quando quem chama não dá uma. **Um certificado que venceu antes de `now` falha, mesmo quando o signatário diz uma hora anterior:** `claimedSigningTime` vem do relógio do próprio signatário e não prova nada. Só é informado quando o conteúdo e a assinatura conferem, e nenhuma conferência o usa. Quem tem a própria prova de quando tinha o arquivo, como o registro do envio, dá esse dia como `now`. `now` é um dia, então um certificado que termina ou começa durante esse dia pode ter um erro de até um dia. `expired` não diz que o resto da cadeia é bom: um certificado que alguém inventou também pode estar vencido. | inspect | RFC 5652 11.3; DEC-600, DEC-604 | convention | n/a |
| `cmsSignature.R8` | `notChecked` sempre tem `revocation` e `signing_time`. Tem `certificate_binding` quando não há `signingCertificateV2`, `signature_policy` quando o signatário diz uma política (`id-aa-ets-sigPolicyId`), `other_signed_attributes` quando há um atributo assinado que estas regras não citam, que pode mudar o que a assinatura quer dizer (uma prova de recebimento, por exemplo), e `unsigned_attributes` quando há atributos não assinados, como um carimbo do tempo ou uma contra-assinatura. A ordem é a desta regra. | inspect | DEC-604 | convention | n/a |
| `cmsSignature.R9` | O `status` geral só é `signatures_ok_revocation_unchecked` quando todos os signatários passam. Nenhum resultado é chamado de "válido". O registro do certificado tem o `chainValid` de `icpCertificate.inspect`, que só fala da cadeia: ninguém conferiu se o certificado foi revogado. Uma conferência que falha é um resultado, não um erro; erros são para um arquivo ou argumento que não pode ser lido. | inspect | DEC-600, DEC-604 | convention | n/a |
| `cmsSignature.R10` | Nenhuma chamada de rede é feita, seja qual for o endereço nos certificados. Uma configuração da plataforma que faz a biblioteca dela buscar certificados (em Java, `com.sun.security.enableAIAcaIssuers`) vem desligada, e ligar é decisão de quem roda o programa. Erros e resultados não trazem nenhuma parte de `content`. | inspect | DEC-600 | convention | n/a |

## Modelo de ameaças

O que tem de valer: um documento, um nome ou um CPF nunca aparece como assinado quando não é. O atacante controla todo o arquivo de assinatura, e pode controlar o documento.

| Ataque | O que impede |
|---|---|
| Mudar o documento depois de assinado | `messageDigest` contra o hash de `content` (R5) |
| Levar uma assinatura real para outro documento | O mesmo, e a assinatura sobre os atributos (R5) |
| Tirar os atributos assinados e dar os bytes deles como documento | Um signatário sem atributos assinados sempre falha (R3) |
| Fazer um certificado com o nome e o CPF de alguém | A cadeia até as raízes da ICP-Brasil; nenhum nome ou CPF é dado antes de tudo passar (R5, R7) |
| Pôr uma raiz falsa no arquivo | Certificados do arquivo nunca são raízes (R7) |
| Dizer um certificado real ao lado da assinatura de outra chave | A assinatura é conferida com a chave desse certificado (R5) |
| Pôr no arquivo um certificado forjado, com o emissor e o número de série ou o key identifier de um verdadeiro | Dois que o signatário diz são ambíguos (R5); o certificado cuja chave conferiu a assinatura é o que é conferido e mostrado (R7) |
| Encher o arquivo de certificados, para causar um erro ou pular uma conferência | O signatário falha (R7) |
| Trocar o certificado por outro da mesma chave | `signingCertificateV2`, quando existe; senão, `notChecked` diz `certificate_binding` (R6, R8) |
| Juntar um signatário que falha, ou esconder um | Todos passam ou o todo falha; cada um tem o seu registro (R9) |
| Copiar uma assinatura, para parecerem duas | A mesma assinatura duas vezes é recusada (R2). **Uma pessoa ainda pode assinar duas vezes,** também com dois certificados: quem precisa de duas pessoas compara os CPFs, e nunca conta `signers` |
| Fazer a chave do signatário assinar bytes escolhidos, que são os atributos de outro documento | **Não impedido,** e não aparece no arquivo. Uma chave nunca deve assinar bytes crus que outra pessoa escolheu |
| Assinar com o certificado de um site ou de uma AC | O extended key usage e a marca de AC (R7). O certificado de um equipamento pode ter o mesmo uso que o de uma pessoa |
| Dizer em um atributo assinado que é só um recibo ou um rascunho | `notChecked` diz `other_signed_attributes` (R8) |
| Pôr um atributo não assinado, para um arquivo bom falhar | Atributos não assinados nunca são lidos (R5) |
| Muitos certificados de AC que podem se encadear entre si | No máximo três certificados de AC entre o signatário e a raiz (`icpCertificate.R3`) |
| Tirar um de vários signatários | **Não impedido.** Cada assinatura é independente. Quem chama compara `signers` com as pessoas que espera |
| Assinar com uma chave roubada depois de o certificado ser revogado | **Não impedido.** `notChecked` diz `revocation` |
| Assinar com um certificado vencido e escrever uma hora antiga | O certificado é conferido no dia de `now`, nunca na hora declarada (R7) |
| Usar um hash fraco ou uma chave curta | R4 |
| Pôr o documento dentro do arquivo, para haver dois em jogo | Recusado (R2) |
| Um arquivo enorme ou profundo, milhares de signatários | Os limites de R1 e R2 |
| Fazer a biblioteca chamar um endereço de um certificado | Nenhuma chamada de rede (R10) |

## Exemplo

Um contrato assinado em 2024 com um certificado que venceu em 2025, conferido em 2026: `status` é `failed`, `failureReason` é `certificate_not_accepted` e `certificateFailure` é `expired`. O documento não mudou e a assinatura é da chave daquele certificado, mas nada aqui prova que ela foi feita antes de 2025. Se o seu sistema guardou o arquivo em 2024-05-10, chame de novo com `now` `2024-05-10`.
