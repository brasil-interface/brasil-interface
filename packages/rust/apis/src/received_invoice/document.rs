//! One document of a reply (`receivedInvoice.R8`, `receivedInvoice.R9`).

use std::io::Read as _;

use base64::Engine as _;
use base64::alphabet::STANDARD;
use base64::engine::{GeneralPurpose, GeneralPurposeConfig};
use flate2::read::MultiGzDecoder;
use roxmltree::Node;

use super::number::has_key_shape;
use super::types::{DocumentType, EventSummary, InvoiceStatus, InvoiceSummary, ReceivedDocument};
use super::xml::{at, attribute, children, parse, text_of};
use crate::http::MEBIBYTE;

/// The namespace of the reply and of every document (`receivedInvoice.R5`).
pub const NFE: &str = "http://www.portalfiscal.inf.br/nfe";
/// The spaces of XML 1.0.
pub const XML_SPACES: [char; 4] = [' ', '\t', '\r', '\n'];

/// The most `<` that are read in a document (`receivedInvoice.R5`).
const MAX_TAGS: usize = 150_000;

/// Bits left over before the `=` do not matter (`receivedInvoice.R8`).
const BASE64: GeneralPurpose = GeneralPurpose::new(
    &STANDARD,
    GeneralPurposeConfig::new().with_decode_allow_trailing_bits(true),
);

/// The key, the invoice and the event of a document.
type Content = (Option<String>, Option<InvoiceSummary>, Option<EventSummary>);

/// The text at a path of NF-e elements, or none when it is absent, empty or comes twice.
pub fn text_at(start: Option<Node<'_, '_>>, path: &[&'static str]) -> Option<String> {
    at(start, NFE, path).and_then(text_of)
}

/// The document of a `docZip`. One that cannot be read is `Unreadable`, and no error (`receivedInvoice.R8`).
pub fn document_of(zipped: Node<'_, '_>) -> ReceivedDocument {
    let xml = unzipped(&text_of(zipped).unwrap_or_default());
    let read = xml.as_deref().and_then(content_of);
    let (r#type, (key, invoice, event)) =
        read.unwrap_or((DocumentType::Unreadable, (None, None, None)));
    ReceivedDocument {
        nsu: attribute(zipped, "NSU").map(str::to_owned),
        schema: attribute(zipped, "schema").map(str::to_owned),
        r#type,
        xml,
        key: key.filter(|key| has_key_shape(key)),
        invoice,
        event,
    }
}

/// The text of a `docZip`, or none for bad base64, gzip or UTF-8, or a text over 1 MiB. The reader takes gzip members in
/// a row as one text, and refuses any other byte after the end.
fn unzipped(content: &str) -> Option<String> {
    let packed = content.replace(XML_SPACES, "");
    let zipped = BASE64.decode(packed).ok()?;
    let mut text = Vec::new();
    // It stops at the limit, before a gzip bomb fills the memory.
    let mut reader = MultiGzDecoder::new(zipped.as_slice()).take(MEBIBYTE + 1);
    let size = reader.read_to_end(&mut text).ok()?;
    String::from_utf8(text)
        .ok()
        .filter(|_| size as u64 <= MEBIBYTE)
}

fn content_of(xml: &str) -> Option<(DocumentType, Content)> {
    let tree = parse(xml, MAX_TAGS)?;
    let root = tree.root_element();
    let name = root.tag_name();
    Some(match (name.namespace(), name.name()) {
        (Some(NFE), "nfeProc") => (DocumentType::Invoice, invoice(root)),
        (Some(NFE), "resNFe") => (DocumentType::InvoiceSummary, invoice_summary(root)),
        (Some(NFE), "procEventoNFe") => (DocumentType::Event, event(root)),
        (Some(NFE), "resEvento") => (DocumentType::EventSummary, event_summary(root)),
        _ => (DocumentType::Other, (None, None, None)),
    })
}

fn invoice(root: Node<'_, '_>) -> Content {
    let info = at(Some(root), NFE, &["NFe", "infNFe"]);
    let id = info.and_then(|info| attribute(info, "Id"));
    let key = id.and_then(|id| id.strip_prefix("NFe")).map(str::to_owned);
    // MOC 7.0, Anexo I, 4.4.1 and 4.4.3.
    let status = text_at(Some(root), &["protNFe", "infProt", "cStat"]);
    let status = status.and_then(|code| match code.as_str() {
        "100" | "150" => Some(InvoiceStatus::Authorized),
        "101" | "151" => Some(InvoiceStatus::Cancelled),
        "110" | "301" | "302" | "303" => Some(InvoiceStatus::Denied),
        _ => None,
    });
    let fields = || {
        let issuer = at(info, NFE, &["emit"])?;
        Some(InvoiceSummary {
            issuer_tax_id: tax_id_at(issuer)?,
            issuer_name: text_at(Some(issuer), &["xNome"])?,
            issued_at: text_at(info, &["ide", "dhEmi"])?,
            total: text_at(info, &["total", "ICMSTot", "vNF"])?,
            status,
        })
    };
    (key, fields(), None)
}

fn invoice_summary(root: Node<'_, '_>) -> Content {
    let text = |name| text_at(Some(root), &[name]);
    // NT 2014.002, 3.11.1.
    let status = text("cSitNFe").and_then(|code| match code.as_str() {
        "1" => Some(InvoiceStatus::Authorized),
        "2" => Some(InvoiceStatus::Denied),
        "3" => Some(InvoiceStatus::Cancelled),
        _ => None,
    });
    let fields = || {
        Some(InvoiceSummary {
            issuer_tax_id: tax_id_at(root)?,
            issuer_name: text("xNome")?,
            issued_at: text("dhEmi")?,
            total: text("vNF")?,
            status,
        })
    };
    (text("chNFe"), fields(), None)
}

fn event(root: Node<'_, '_>) -> Content {
    let info = at(Some(root), NFE, &["evento", "infEvento"]);
    let fields = || {
        Some(EventSummary {
            code: text_at(info, &["tpEvento"])?,
            sequence: text_at(info, &["nSeqEvento"])?,
            description: text_at(info, &["detEvento", "descEvento"])?,
            occurred_at: text_at(info, &["dhEvento"])?,
            // The protocol of the event itself: detEvento may have the one of the invoice.
            protocol: text_at(Some(root), &["retEvento", "infEvento", "nProt"])?,
        })
    };
    (text_at(info, &["chNFe"]), None, fields())
}

fn event_summary(root: Node<'_, '_>) -> Content {
    let text = |name| text_at(Some(root), &[name]);
    let fields = || {
        Some(EventSummary {
            code: text("tpEvento")?,
            sequence: text("nSeqEvento")?,
            description: text("xEvento")?,
            occurred_at: text("dhEvento")?,
            protocol: text("nProt")?,
        })
    };
    (text("chNFe"), None, fields())
}

/// The CNPJ or the CPF. A layout has one of them, so both is a field that comes twice.
fn tax_id_at(issuer: Node<'_, '_>) -> Option<String> {
    let found = |name| children(issuer, NFE, name).next().is_some();
    let name = if found("CNPJ") { "CNPJ" } else { "CPF" };
    if name == "CNPJ" && found("CPF") {
        return None;
    }
    text_at(Some(issuer), &[name])
}
