# Pessoa de teste (`testPerson`)

> Catálogo (gerado, não editar): família `check-digit-documents` · `testPerson.fromSeed` (official, read)
>
> Este texto em PT-BR é o normativo (C-DOC-1). Deve ter os mesmos ids de regra que `rules.en.md`.

## O que é

Cria uma pessoa inventada, com nome, nascimento, CPF, telefone e endereço que combinam entre si. A mesma semente dá a mesma pessoa nas dez linguagens, então um teste pode repeti-la. Só para teste: os dados são inventados, mas o CPF e o telefone são válidos na forma e podem coincidir com os de alguém. Nunca envie mensagem nem consulte um cadastro com eles.

## Fontes

| Id | Fonte | Tier | Localização | Status | Notas |
|---|---|---|---|---|---|
| `ibge-nomes-2022` | IBGE, Nomes no Brasil, Censo 2022 | 1 | ranking nacional: nomes F, nomes M, sobrenomes; 30 primeiros | read | Nomes mais comuns, sem acento, como o IBGE publica |
| `rfb-folheto-cpf` | Receita Federal, folheto do CPF | 1 | Regiões Fiscais | read | O nono dígito é a Região Fiscal do domicílio; São Paulo é 8 |
| `rfb-composicao` | Receita Federal, composição | 1 | Superintendências Regionais | read | Estados de cada Região Fiscal |
| `ietf-rfc2606` | RFC 2606 | 1 | seção 3 | read | `example.com` é reservado e não recebe e-mail de ninguém |

## Funções

| Id | Tipo | Assinatura (canônica) | Opções | Erros |
|---|---|---|---|---|
| `testPerson.fromSeed` | convert | `(seed: int) -> record<FakePerson>` com `FakePerson = { name: string, sex: string, birthDate: date, motherName: string, cpf: string, email: string, phone: string, street: string, number: string, neighborhood: string, city: string, municipalityCode: string, uf: string, cep: string }` | nenhuma | `invalid_input` |

## Normalização

Não há texto de entrada.

## Regras

| Id | Enunciado | Vale para | Fonte (id + localização) | Proveniência | Status |
|---|---|---|---|---|---|
| `testPerson.R1` | `seed` é um número inteiro de 1 a 2147483646. Outro valor gera `invalid_input` | fromSeed | DEC-409 | convention | n/a |
| `testPerson.R2` | Os sorteios vêm de um gerador fixo. O estado começa em `seed`. Cada passo faz `estado = estado × 48271 mod 2147483647`, e `sorteio(n)` dá um passo e devolve `estado mod n`. Dois passos são descartados antes do primeiro sorteio. As regras abaixo sorteiam na ordem em que estão escritas | fromSeed | DEC-409 | convention | n/a |
| `testPerson.R3` | A tabela `names` tem os 30 nomes femininos, os 30 masculinos e os 30 sobrenomes mais comuns do Censo 2022, na ordem do IBGE, sem acento | fromSeed | `ibge-nomes-2022` ranking nacional | official | read |
| `testPerson.R4` | `sex` é `F` se `sorteio(2)` for 0, senão `M`. O nome é o item `sorteio(30)` da lista desse sexo. O sobrenome da mãe é o item `i = sorteio(30)`, e o último é o item `(i + 1 + sorteio(29)) mod 30`, sempre diferente. `name` junta os três nessa ordem. `motherName` é o item `sorteio(30)` dos nomes femininos e o sobrenome `i` | fromSeed | DEC-410 | convention | n/a |
| `testPerson.R5` | `birthDate` tem o ano `1950 + sorteio(55)`, o mês `1 + sorteio(12)` e o dia `1 + sorteio(28)`: um adulto, num dia que existe em qualquer mês | fromSeed | DEC-410 | convention | n/a |
| `testPerson.R6` | O lugar é a linha `sorteio(27)` da tabela `places`: `uf`, a capital em `city`, o código do IBGE em `municipalityCode`, o DDD, a maior faixa de CEP confirmada da UF e a Região Fiscal. As linhas seguem a ordem de `state.list` | fromSeed | `state.R1`, `municipality.R8`, `areaCode.R2`, `cep.R19` | convention | n/a |
| `testPerson.R7` | O nono dígito de `cpf` é a Região Fiscal da UF. O primeiro é `k = sorteio(9)`, mais 1 quando `k` é maior ou igual à região: assim os dígitos nunca são todos iguais. Do segundo ao oitavo, é `sorteio(10000000)` com 7 dígitos, com zeros à esquerda. Os dois últimos seguem `cpf.R3` e `cpf.R4` | fromSeed | `rfb-folheto-cpf` Regiões Fiscais; `rfb-composicao` Superintendências Regionais | official | read |
| `testPerson.R8` | `phone` é o DDD, `9` e `sorteio(100000000)` com 8 dígitos, com zeros à esquerda: um celular na forma canônica de `phone.parse` | fromSeed | `phone.R4` | convention | n/a |
| `testPerson.R9` | `cep` é o começo da faixa mais `sorteio(tamanho da faixa)`, com 8 dígitos. `number` é `1 + sorteio(9999)`, como texto. `street` é sempre `Rua de Teste` e `neighborhood`, `Bairro de Teste`. O CEP é da UF, mas pode não ser da capital nem existir | fromSeed | `cep.R19`, DEC-410 | convention | n/a |
| `testPerson.R10` | `email` é o primeiro nome, o último sobrenome e a semente, em minúsculas e com um ponto entre eles, em `example.com`, um domínio reservado | fromSeed | `ietf-rfc2606` section 3 | official | read |
| `testPerson.R11` | A pessoa é inventada e serve só para teste. Um nome, um CPF ou um telefone pode coincidir com o de uma pessoa real | fromSeed | C-SIG-5 | convention | n/a |

## Casos de borda

- A mesma semente dá a mesma pessoa em qualquer versão da biblioteca com a mesma `specVersion`. Uma mudança nas tabelas muda as pessoas e entra nas notas da versão.
- Sementes vizinhas dão pessoas diferentes, então `1`, `2`, `3` servem para uma lista.
- A distribuição não imita a do país: cada UF sai com a mesma frequência.

## Exemplos

| Entrada | Função | Resultado | Regras | Tipo de origem do caso |
|---|---|---|---|---|
| `1` | fromSeed | `{"name": "Fernanda Santos Vieira", "sex": "F", "birthDate": "1955-12-12", "motherName": "Alice Santos", "cpf": "30328747262", "email": "fernanda.vieira.1@example.com", "phone": "68938531149", "street": "Rua de Teste", "number": "4240", "neighborhood": "Bairro de Teste", "city": "Rio Branco", "municipalityCode": "1200401", "uf": "AC", "cep": "69947913"}` | R2, R3, R4, R10, R11 | derived |
| `2` | fromSeed | `{"name": "Luiz Goncalves Alves", "sex": "M", "birthDate": "1960-11-08", "motherName": "Bruna Goncalves", "cpf": "43173847288", "email": "luiz.alves.2@example.com", "phone": "92929578651", "street": "Rua de Teste", "number": "63", "neighborhood": "Bairro de Teste", "city": "Manaus", "municipalityCode": "1302603", "uf": "AM", "cep": "69868179"}` | R2, R5 | derived |
| `2147483646` | fromSeed | `{"name": "Jose Lima Rocha", "sex": "M", "birthDate": "1957-09-05", "motherName": "Helena Lima", "cpf": "97154900342", "email": "jose.rocha.2147483646@example.com", "phone": "85908952498", "street": "Rua de Teste", "number": "4178", "neighborhood": "Bairro de Teste", "city": "Fortaleza", "municipalityCode": "2304400", "uf": "CE", "cep": "60976734"}` | R1, R2 | derived |
| `0` | fromSeed | `invalid_input` | R1 | convention |

## Pontos em aberto

1. **Telefone sem dono.** Nenhuma fonte lida reserva números brasileiros para testes ou ficção, como o `555-01xx` dos Estados Unidos. Se a Anatel reservar, R8 passa a usá-los.
2. **RG, título de eleitor e outros documentos.** Ficam de fora: os geradores de cada área já os fazem.
