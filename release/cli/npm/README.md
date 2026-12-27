# brasili

Command line and MCP server for Brazilian documents, municipalities, holidays, amounts in words, Pix codes, boletos and public APIs.

```sh
npm install -g @brasil-interface/brasili
brasili cpf is-valid 172.868.097-25
npx @brasil-interface/brasili mcp
```

npm installs the binary for your system from one of the `@brasil-interface/brasili-<os>-<cpu>` packages; nothing is downloaded by an install script. Builds: Linux x64 and arm64, macOS arm64 and x64, Windows x64. Docs: https://brasil-interface.com.br/cli/

## Data licences

The MIT licence covers the code. Some bundled tables have their own terms: CID-10 (rights of WHO, CBCD/FSP-USP and Edusp; the source says the files may not be sold), CBO (CC BY-ND 3.0) and the bank list (ODbL 1.0). Read [NOTICE](https://github.com/brasil-interface/brasil-interface/blob/main/NOTICE) and the table notices (`brasili notice` prints them) before you sell or charge for a product that contains them.
