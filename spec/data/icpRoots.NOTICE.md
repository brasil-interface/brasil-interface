# ICP-Brasil Root Certificates Notice

The trusted root certificates in `icpRoots.json` (`ICP-Brasilv5` and `ICP-Brasilv12`) are public certificates published by the Instituto Nacional de Tecnologia da Informação (ITI), the Brazilian Root Certification Authority (AC-Raiz), under Medida Provisória nº 2.200-2/2001.

- Source archive: `https://acraiz.icpbrasil.gov.br/credenciadas/CertificadosAC-ICP-Brasil/ACcompactado.zip`
- Included roots:
  - **v5** (RSA-4096, expires `2029-03-02`): `CA:A5:3F:C6:09:1C:69:51:88:7C:97:6E:37:8F:6E:F8:9A:A6:37:7C:55:D9:7B:64:75:42:2B:71:ED:7E:9B:17`
  - **v12** (RSA-4096, expires `2037-10-22`): `D8:47:8E:37:CE:19:C6:90:CF:65:73:81:E6:8F:E6:00:E4:E1:A0:42:53:68:30:F0:68:47:E0:3E:55:4C:4B:01`
- Excluded roots: `v6` (Ed448), `v7` (non-standard OID `1.3.6.1.4.1.44588.2.1`), `v10` (SSL/TLS only), `v11` (Code Signing only). See `DEC-600`.
- Every update to `icpRoots.json` must cross-check SHA-256 fingerprints against independent auditor WebTrust reports and Diário Oficial da União (`in.gov.br`) acts, and be reviewed by a human in a pull request.
