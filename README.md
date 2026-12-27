![brasil-interface cover: Brazilian documents and data, the same in 10 languages. A grid of cream diamonds on green.](docs/public/brand/cover.png)

# brasil-interface

Brazilian documents and data (CPF, CNPJ, PIS, CNH, título de eleitor, RENAVAM and more) in 10 languages, from one spec that cites its sources.

v2 is being rebuilt from scratch. The contract lives in [`spec/`](spec/). v1 is kept at tag `legacy-v1`.

## Develop

```sh
nix develop            # every toolchain
make help              # verbs
make pre-push          # before a push to a pull request: repo checks, fmt and lint of the units you changed
make full              # what CI runs, for the units you touched
```

## Data licences

The MIT licence covers the code. Some bundled tables have their own terms: CID-10 (rights of WHO, CBCD/FSP-USP and Edusp; the source says the files may not be sold), CBO (CC BY-ND 3.0) and the bank list (ODbL 1.0). Read [NOTICE](NOTICE) and the table notices in [`spec/data`](spec/data/) (`cid10.NOTICE.md`, `cbo.NOTICE.md`, `banks.NOTICE.md`) before you sell or charge for a product that contains them.
