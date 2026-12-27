# brasil_interface

Brazilian documents (CPF, CNPJ, PIS, CNH, voter ID, RENAVAM, state registration), IBGE municipality codes, holidays, amounts in words, Pix codes and boletos. Zero runtime dependencies. The public API clients are in `brasil_interface_apis`.

```rust
use brasil_interface::cpf;
assert!(cpf::is_valid("172.868.097-25"));
```

Rules come from the shared spec in `spec/`. Errors carry the spec kind (`Error::kind`).

## Data licences

The MIT licence covers the code. Some bundled tables have their own terms: CID-10 (rights of WHO, CBCD/FSP-USP and Edusp; the source says the files may not be sold), CBO (CC BY-ND 3.0) and the bank list (ODbL 1.0). Read [NOTICE](https://github.com/brasil-interface/brasil-interface/blob/main/NOTICE) and the table notices in this package (`cid10.NOTICE.md`, `cbo.NOTICE.md`, `banks.NOTICE.md`) before you sell or charge for a product that contains them.
