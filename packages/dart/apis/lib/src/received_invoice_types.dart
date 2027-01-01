/// The service to ask (receivedInvoice.R1).
enum Environment {
  /// The real one.
  production('1', 'https://www1.nfe.fazenda.gov.br'),

  /// The one for tests ("homologação").
  test('2', 'https://hom1.nfe.fazenda.gov.br');

  new(this.code, this.url);

  /// Its `tpAmb`.
  final String code;

  /// Its address.
  final String url;
}

/// What every request needs. Its printed form shows no value
/// (receivedInvoice.R10).
sealed class ReceivedInvoiceRequest {
  /// Creates a request.
  const new({
    required this.certificatePem,
    required this.privateKeyPem,
    required this.taxId,
    this.environment,
    this.stateCode,
  });

  /// The certificate of the company or person in PEM, then any others of its
  /// chain.
  final String certificatePem;

  /// The key of the certificate in PEM, not encrypted. Keep it as you keep a
  /// password.
  final String privateKeyPem;

  /// The CNPJ, letters included, or the CPF to read for, with or without its
  /// mask.
  final String taxId;

  /// The service to ask. Null is [Environment.production].
  final Environment? environment;

  /// The IBGE code of a state, e.g. `35`, or null.
  final String? stateCode;
}

/// What `listSince` needs.
final class ListSinceRequest extends ReceivedInvoiceRequest {
  /// Creates a request.
  const new({
    required super.certificatePem,
    required super.privateKeyPem,
    required super.taxId,
    this.afterNsu,
    super.environment,
    super.stateCode,
  });

  /// The [ReceivedInvoicePage.lastNsu] of the page before. Null is `0`, the
  /// start.
  final String? afterNsu;
}

/// What `getByNsu` needs.
final class GetByNsuRequest extends ReceivedInvoiceRequest {
  /// Creates a request.
  const new({
    required super.certificatePem,
    required super.privateKeyPem,
    required super.taxId,
    required this.nsu,
    super.environment,
    super.stateCode,
  });

  /// The NSU, 1 to 15 digits.
  final String nsu;
}

/// What `getByKey` needs.
final class GetByKeyRequest extends ReceivedInvoiceRequest {
  /// Creates a request.
  const new({
    required super.certificatePem,
    required super.privateKeyPem,
    required super.taxId,
    required this.key,
    super.environment,
    super.stateCode,
  });

  /// An NF-e key of model 55.
  final String key;
}

/// The answer of `listSince` (receivedInvoice.R7).
final class ReceivedInvoicePage {
  /// Creates a page.
  const new({
    required this.documents,
    required this.lastNsu,
    required this.maxNsu,
    required this.hasMore,
  });

  /// At most 50, in the order sent.
  final List<ReceivedDocument> documents;

  /// Keep it, and send it as the next [ListSinceRequest.afterNsu].
  final String lastNsu;

  /// The last NSU that the service has.
  final String maxNsu;

  /// When false, wait one hour before the next call: an earlier one blocks the
  /// CNPJ.
  final bool hasMore;
}

/// What a document is (receivedInvoice.R8).
enum DocumentType {
  /// A whole invoice (`nfeProc`).
  invoice,

  /// A summary of an invoice (`resNFe`).
  invoiceSummary,

  /// A whole event (`procEventoNFe`).
  event,

  /// A summary of an event (`resEvento`).
  eventSummary,

  /// Another document.
  other,

  /// A document that could not be read. Its NSU still counts.
  unreadable,
}

/// One document. Its XML signature is not checked (receivedInvoice.R9).
final class ReceivedDocument {
  /// Creates a document.
  const new({
    required this.nsu,
    required this.schema,
    required this.type,
    this.xml,
    this.key,
    this.invoice,
    this.event,
  });

  /// Its NSU, as sent.
  final String? nsu;

  /// The schema that the service names, e.g. `resNFe_v1.01.xsd`.
  final String? schema;

  /// What it is.
  final DocumentType type;

  /// The text as sent, to store. Null for bad base64, gzip or UTF-8, or a text
  /// over 1 MiB.
  final String? xml;

  /// The NF-e key, or null when it has none of the right shape.
  final String? key;

  /// Null when a field of it, the status apart, is absent, empty or comes
  /// twice.
  final InvoiceSummary? invoice;

  /// Null when a field of it is absent, empty or comes twice.
  final EventSummary? event;
}

/// The status of an invoice (receivedInvoice.R9).
enum InvoiceStatus {
  /// The tax authority accepted it.
  authorized,

  /// The tax authority denied it.
  denied,

  /// The issuer cancelled it.
  cancelled,
}

/// The main fields of an invoice, as sent.
final class InvoiceSummary {
  /// Creates a summary.
  const new({
    required this.issuerTaxId,
    required this.issuerName,
    required this.issuedAt,
    required this.total,
    required this.status,
  });

  /// The CNPJ or CPF of the issuer.
  final String issuerTaxId;

  /// The name of the issuer.
  final String issuerName;

  /// When it was issued.
  final String issuedAt;

  /// The total, e.g. `1234.50`.
  final String total;

  /// Null when the document does not say one of the three.
  final InvoiceStatus? status;
}

/// The main fields of an event, as sent.
final class EventSummary {
  /// Creates a summary.
  const new({
    required this.code,
    required this.sequence,
    required this.description,
    required this.occurredAt,
    required this.protocol,
  });

  /// The code of its type, e.g. `110111`.
  final String code;

  /// Its number among the ones of this type.
  final String sequence;

  /// Its description.
  final String description;

  /// When it happened.
  final String occurredAt;

  /// The protocol of the event itself.
  final String protocol;
}
