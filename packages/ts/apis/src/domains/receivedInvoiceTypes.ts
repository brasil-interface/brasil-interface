import type { ClientOptions } from "../http.js";

/** What the three functions of `receivedInvoice` need. */
export interface ReceivedInvoiceRequest {
  /** The certificate of the company or person in PEM, then any others of its chain, in any order. */
  certificatePem: string;
  /** The key of the certificate in PEM, not encrypted. Keep it as you keep a password. */
  privateKeyPem: string;
  /** The CNPJ, letters included, or the CPF to read for, with or without its mask. */
  taxId: string;
  /** Default `production`. */
  environment?: "production" | "test";
  /** The IBGE code of a state, e.g. `35`. */
  stateCode?: string;
}

export interface ListSinceRequest extends ReceivedInvoiceRequest {
  /** The `lastNsu` of the page before. Default `0`. */
  afterNsu?: string;
}

export interface GetByNsuRequest extends ReceivedInvoiceRequest {
  nsu: string;
}

export interface GetByKeyRequest extends ReceivedInvoiceRequest {
  /** An NF-e key, of model 55. */
  key: string;
}

/** `baseUrl` is only for a fake server, `https://127.0.0.1:<port>/`, and needs `serverCaPem` (receivedInvoice.R1). */
export interface ReceivedInvoiceOptions extends ClientOptions {
  /** The only root trusted for the fake server, in PEM. */
  serverCaPem?: string;
}

/** The main fields of an invoice, as sent. */
export interface InvoiceSummary {
  readonly issuerTaxId: string;
  readonly issuerName: string;
  readonly issuedAt: string;
  readonly total: string;
  /** Null when the document does not say one of the three. */
  readonly status: "authorized" | "denied" | "cancelled" | null;
}

/** The main fields of an event, as sent. */
export interface EventSummary {
  readonly code: string;
  readonly sequence: string;
  readonly description: string;
  readonly occurredAt: string;
  readonly protocol: string;
}

/** One document. Its XML signature is not checked (receivedInvoice.R9). */
export interface ReceivedDocument {
  readonly nsu: string | null;
  /** The schema the service names, e.g. `resNFe_v1.01.xsd`, or null when it names none. */
  readonly schema: string | null;
  readonly type:
    | "invoice"
    | "invoiceSummary"
    | "event"
    | "eventSummary"
    | "other"
    /** The document could not be read. Its NSU still counts, and `xml` has the text when there is one. */
    | "unreadable";
  /** The text as sent, to store. Null for bad base64, gzip or UTF-8, or a text over 1 MiB. */
  readonly xml: string | null;
  /** The NF-e key, or null when the document has none of the right shape. */
  readonly key: string | null;
  /** Null when a field of it, `status` apart, is absent, empty or comes twice. */
  readonly invoice: InvoiceSummary | null;
  /** Null when a field of it is absent, empty or comes twice. */
  readonly event: EventSummary | null;
}

export interface ReceivedInvoicePage {
  /** At most 50, in the order sent. */
  readonly documents: readonly ReceivedDocument[];
  /** Keep it, and send it as the next `afterNsu`. */
  readonly lastNsu: string;
  readonly maxNsu: string;
  /**
   * When false, wait one hour before the next call: an earlier one blocks the CNPJ for one hour, and each call during
   * the block starts the hour again (receivedInvoice.R7).
   */
  readonly hasMore: boolean;
}
