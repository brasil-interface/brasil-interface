# Aviso: tabela CID-10 (`spec/data/cid10.json`)

A licença MIT deste projeto cobre o código. **Ela não cobre esta tabela.** A tabela mantém os termos próprios, citados abaixo.

Quem vender ou cobrar por um produto que contenha esta tabela deve antes conferir esses termos ou obter permissão dos titulares dos direitos.

Título: CID-10, Classificação Estatística Internacional de Doenças e Problemas Relacionados à Saúde, 10ª revisão, edição V2008 do DATASUS, lista de subcategorias
Titulares dos direitos, segundo a página de copyright: Organização Mundial de Saúde (OMS), copyright da CID-10; Centro Colaborador da OMS para a Classificação de Doenças em Português (CBCD) / Faculdade de Saúde Pública da Universidade de São Paulo (FSP-USP), tradução para o português; Edusp - Editora da Universidade de São Paulo, publicação e distribuição em português
Fonte: DATASUS, http://www2.datasus.gov.br/cid10/V2008/cid10.htm, arquivo CID10CSV.zip, tabela CID-10-SUBCATEGORIAS.CSV
Termos: http://www2.datasus.gov.br/cid10/V2008/copyright.htm (a página não nomeia uma licença)

## Termos, citados da página de copyright

> Os arquivos contidos neste CD-ROM são de distribuição gratuita, não podendo ser comercializados sob nenhuma forma. Os arquivos não substituem a CID-10 em formato livro, apenas auxilia paralelamente os codificadores.

> O copyright da CID-10 pertence à Organização Mundial de Saúde - OMS, Genebra, Suiça.

> Os direitos de tradução da CID-10 para a língua portuguesa são reservados ao Centro Colaborador da OMS para a Classificação de Doenças em Português (Centro Brasileiro de Classificação de Doenças) - CBCD / Faculdade de Saúde Pública da Universidade de São Paulo FSP-USP.

> Os direitos de publicação e distribuição da CID-10 em português pertencem à Edusp - Editora da Universidade de São Paulo.

> Os arquivos em formato eletrônico da CID-10 (formato Help, HTML, texto, de pesquisa) foram elaborados para CBCD. Estes arquivos podem ser utilizados livremente em instalações de usuários. Desenvolvedores de sistemas também podem utilizá-los, desde que sejam dados os devidos créditos e não seja cobrado pelo seu uso.

## Alterações

As 12.451 linhas do arquivo estão na tabela. Das oito colunas, ficam cinco, com nomes em inglês ou em camelCase: SUBCAT (`code`), DESCRICAO (`description`), CLASSIF (`classif`), RESTRSEXO (`restrSexo`) e CAUSAOBITO (`causaObito`). DESCRABREV, REFER e EXCLUIDOS ficam de fora. As linhas estão em ordem de código. Campo vazio vira nulo. Um espaço no fim da descrição de B250 sai. O formato vai de CSV em latin-1 para JSON em UTF-8 e para as tabelas geradas em cada linguagem. Os demais valores ficam como estão.

## Sem vínculo

Este projeto não tem apoio nem vínculo com a OMS, o CBCD, a FSP-USP, a Edusp ou o DATASUS, e nenhum deles endossa este projeto.

A decisão de incluir esta tabela é do responsável pelo projeto (DEC-372). A leitura dos termos é do projeto e não é parecer jurídico.

## In English

This project's MIT licence covers the code. **It does not cover this table**, which keeps its own terms. The rights holders named by the source are the World Health Organization (WHO), CBCD / FSP-USP (Portuguese translation) and Edusp (publication and distribution in Portuguese). The source says that the files are free to distribute and may not be sold in any form, and that system developers may use them if due credit is given and no charge is made for their use. Anyone who sells or charges for a product that contains this table must first check those terms or get permission from the rights holders. This project is not affiliated with or endorsed by WHO, CBCD, FSP-USP, Edusp or DATASUS. Our reading of the terms is not legal advice.
