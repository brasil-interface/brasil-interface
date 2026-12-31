import { gzipSync } from "node:zlib";
import { keyCheckDigit } from "../../src/digits.js";

// Invented companies and documents. The layouts are the ones of NT 2014.002 and of its schemas.
export const NFE = "http://www.portalfiscal.inf.br/nfe";
export const WSDL = "http://www.portalfiscal.inf.br/nfe/wsdl/NFeDistribuicaoDFe";
export const TAX_ID = "12ABC34501DE35";
export const ISSUER = "11222333000181";

/** A key with the right check digit. */
export function keyOf(model = "55"): string {
  const body = `3526${"12"}${ISSUER}${model}0010000000011${"00000001"}`;
  return body + keyCheckDigit(body);
}

export const KEY = keyOf();

export const SUMMARY = [
  `<resNFe xmlns="${NFE}" versao="1.01"><chNFe>${KEY}</chNFe><CNPJ>${ISSUER}</CNPJ>`,
  "<xNome>Empresa Inventada &amp; Cia</xNome><IE>ISENTO</IE><dhEmi>2026-12-01T10:00:00-03:00</dhEmi>",
  "<tpNF>1</tpNF><vNF>1234.50</vNF><dhRecbto>2026-12-01T10:00:05-03:00</dhRecbto>",
  "<nProt>135260000000001</nProt><cSitNFe>1</cSitNFe></resNFe>",
].join("");

export const INVOICE = [
  `<?xml version="1.0" encoding="UTF-8"?><nfeProc xmlns="${NFE}" versao="4.00"><NFe>`,
  `<infNFe Id="NFe${KEY}" versao="4.00"><ide><dhEmi>2026-12-01T10:00:00-03:00</dhEmi></ide>`,
  `<emit><CNPJ>${ISSUER}</CNPJ><xNome>Empresa Inventada</xNome></emit>`,
  "<dest><CNPJ>99999999000191</CNPJ><xNome>Outra Empresa</xNome></dest>",
  "<total><ICMSTot><vNF>10.00</vNF></ICMSTot></total></infNFe></NFe>",
  `<protNFe versao="4.00"><infProt><chNFe>${KEY}</chNFe><cStat>100</cStat></infProt></protNFe>`,
  "</nfeProc>",
].join("");

export const EVENT = [
  `<procEventoNFe xmlns="${NFE}" versao="1.00"><evento versao="1.00"><infEvento Id="ID1">`,
  `<chNFe>${KEY}</chNFe><dhEvento>2026-12-02T10:00:00-03:00</dhEvento><tpEvento>110111</tpEvento>`,
  '<nSeqEvento>1</nSeqEvento><detEvento versao="1.00"><descEvento>Cancelamento</descEvento>',
  "<nProt>135260000000001</nProt></detEvento></infEvento></evento>",
  '<retEvento versao="1.00"><infEvento><cStat>135</cStat><nProt>135260000000002</nProt>',
  "</infEvento></retEvento></procEventoNFe>",
].join("");

export const EVENT_SUMMARY = [
  `<resEvento xmlns="${NFE}" versao="1.01"><cOrgao>35</cOrgao><CNPJ>${ISSUER}</CNPJ>`,
  `<chNFe>${KEY}</chNFe><dhEvento>2026-12-02T10:00:00-03:00</dhEvento><tpEvento>110110</tpEvento>`,
  "<nSeqEvento>2</nSeqEvento><xEvento>Carta de Correcao</xEvento>",
  "<dhRecbto>2026-12-02T10:00:01-03:00</dhRecbto><nProt>135260000000003</nProt></resEvento>",
].join("");

/** A `docZip` with this text in it. */
export function zip(xml: string | Buffer, nsu = "000000000000007", schema = "x_v1.01.xsd"): string {
  return raw(gzipSync(xml).toString("base64"), nsu, schema);
}

/** A `docZip` with this text as it is. */
export function raw(content: string, nsu = "000000000000007", schema = "x_v1.01.xsd"): string {
  return `<docZip NSU="${nsu}" schema="${schema}">${content}</docZip>`;
}

/** The SOAP reply around a `retDistDFeInt`. The motive quotes the request, as a bad server could. */
export function soap(content: string, namespace = NFE): string {
  return [
    '<?xml version="1.0" encoding="utf-8"?>',
    '<soap:Envelope xmlns:soap="http://schemas.xmlsoap.org/soap/envelope/"><soap:Body>',
    `<nfeDistDFeInteresseResponse xmlns="${WSDL}"><nfeDistDFeInteresseResult>`,
    `<retDistDFeInt xmlns="${namespace}" versao="1.01"><tpAmb>1</tpAmb><verAplic>1.4.0</verAplic>`,
    `${content}</retDistDFeInt></nfeDistDFeInteresseResult></nfeDistDFeInteresseResponse>`,
    "</soap:Body></soap:Envelope>",
  ].join("");
}

/** A reply with a status and, when given, documents. */
export function answer(
  cStat: string,
  documents: readonly string[] = [],
  { last = "000000000000007", max = "000000000000007" } = {},
): string {
  const batch =
    documents.length > 0 ? `<loteDistDFeInt>${documents.join("")}</loteDistDFeInt>` : "";
  return soap(
    [
      `<cStat>${cStat}</cStat><xMotivo>server motive ${TAX_ID}</xMotivo>`,
      "<dhResp>2026-12-30T10:00:00-03:00</dhResp>",
      `<ultNSU>${last}</ultNSU><maxNSU>${max}</maxNSU>${batch}`,
    ].join(""),
  );
}
