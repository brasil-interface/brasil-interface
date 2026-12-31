# Tribunais por código CNJ (`court`)

> Catálogo (gerado, não editar): família `legal-and-registries` · `court.get` (official, read), `court.isValid` (official, read), `court.list` (official, read)

## O que é

O número único do processo (`NNNNNNN-DD.AAAA.J.TR.OOOO`) diz o tribunal em três dígitos: `J`, o segmento, e `TR`, o tribunal. `court` dá o nome e a sigla desse código, sem rede. O domínio só acrescenta: `legalProcess` e o que `legalProcess.getInfo` devolve não mudam.

## Fontes

| Id | Fonte | Tier | Localização | Status | Notas |
|---|---|---|---|---|---|
| `cnj-res-65-2008-compilada` | CNJ, Resolução 65/2008, texto compilado | 1 | art. 1º, §§ 4º e 5º; Anexos I a VII | read | decide os códigos; já traz a Resolução 477/2022 (TRF6, 4.06) |
| `cnj-tribunais` | CNJ, diretório de tribunais | 1 | página inteira | read | nome e sigla; a página não tem data |

## Funções

| Spec id | Kind | Signature (canonical) | Options | Errors |
|---|---|---|---|---|
| `court.isValid` | predicate | `(value: string) -> bool` | nenhuma | nenhum (devolve false) |
| `court.get` | lookup | `(value: string) -> CourtInfo or none` | nenhuma | nenhum (C-NULL-1) |
| `court.list` | list | `() -> list of CourtInfo` | nenhuma | nenhum |

## Regras

| Id da regra | Enunciado | Aplica-se a | Fonte (id + localização) | Proveniência | Status |
|---|---|---|---|---|---|
| `court.R1` | No número único do processo, `J` é um dígito e diz o segmento do Judiciário, e `TR` são dois dígitos e dizem o tribunal. No segmento 7, `TR` de 01 a 12 é a Circunscrição Judiciária Militar | todas | cnj-res-65-2008-compilada (art. 1º, §§ 4º e 5º) | official | read |
| `court.R2` | A tabela `data.court` tem os 107 códigos dos Anexos I a VII: 100, 200 e 300; 401 a 406 e 490; 500 a 524 e 590; 600 a 627; 700 a 712; 801 a 827; 913, 921 e 926. O anexo decide o código. O nome e a sigla são os do diretório de tribunais do CNJ. Uma circunscrição militar não está no diretório e leva o nome do Anexo V | todas | cnj-res-65-2008-compilada (Anexos I a VII); cnj-tribunais (nome e sigla de cada tribunal) | official | read |
| `court.R3` | O diretório não imprime sigla para o próprio CNJ, para os 27 tribunais regionais eleitorais nem para as 12 circunscrições militares. Para eles a biblioteca usa `CNJ`, `TRE-` com a sigla do estado (`TRE-SP`) e o número com `CJM` (`1ª CJM`). `TRE-` e `CJM` são rótulos nossos, não da fonte (DEC-752) | todas | C-* | convention | - |
| `court.R4` | Normalização. Um valor que não é texto não é valor (C-NORM-1). Um texto com mais de 256 pontos de código, contados antes do trim, é recusado (C-NORM-8). Depois saem os espaços do começo e do fim (C-NORM-2). Os separadores são o ponto, o hífen e o espaço ASCII, em qualquer posição, e saem (C-NORM-3). Restam três dígitos ASCII, `JTR`. Qualquer outro caractere torna o valor inválido (C-NORM-4) | todas | C-* | convention | - |
| `court.R5` | `isValid` diz se o valor, depois de R4, é um dos 107 códigos de R2. Nunca levanta erro | todas | C-* | convention | - |
| `court.R6` | `get` devolve o registro do código: `code` são os três dígitos sem separador (C-NORM-6), `branch` é o `J`, `court` é o `TR`, `acronym` é a sigla e `name` é o nome. Um valor que não é um dos 107 códigos dá none (C-NULL-1). Nunca levanta erro | todas | C-* | convention | - |
| `court.R7` | `list` devolve os 107 registros, em ordem crescente de código (C-NULL-2) | todas | C-* | convention | - |

## Casos de borda

- `6.25` é o TRE de Sergipe e `6.26` é o de São Paulo, como em `8.25` e `8.26`. O art. 1º, § 5º pede ordem alfabética, mas os anexos põem Sergipe antes de São Paulo. O anexo decide.
- `4.90` e `5.90` são os conselhos da Justiça Federal e da Justiça do Trabalho. Não existe `6.90`.
- O segmento 9 só tem três tribunais: 13, 21 e 26.
- Um código do segmento 7 de 01 a 12 não é um tribunal, é uma circunscrição.
