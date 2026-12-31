# frozen_string_literal: true

require "zlib"

module BrasilInterface
  module Apis
    # The documents of a reply of ReceivedInvoice (receivedInvoice.R5, R8, R9).
    module ReceivedDocuments
      # The namespace of the reply and of every document.
      NFE = "http://www.portalfiscal.inf.br/nfe"
      MAX_DOCUMENT = Http::MEBIBYTE # after gzip (receivedInvoice.R4)
      MAX_TAGS = 150_000 # the `<` of a document (receivedInvoice.R5)
      CHUNK = 4096 # bytes given to zlib at a time: they can become a thousand times as many
      GZIP = 16 + Zlib::MAX_WBITS
      BASE64 = %r{\A[A-Za-z0-9+/]*={0,2}\z}
      # The cStat of a protocol: MOC 7.0, Anexo I, 4.4.1 and 4.4.3.
      PROTOCOL_STATUS = {
        "100" => :authorized, "150" => :authorized, "101" => :cancelled, "151" => :cancelled,
        "110" => :denied, "301" => :denied, "302" => :denied, "303" => :denied
      }.freeze
      # The cSitNFe of a summary: NT 2014.002, 3.11.1.
      SUMMARY_STATUS = {"1" => :authorized, "2" => :denied, "3" => :cancelled}.freeze

      module_function

      # The document of a docZip. One that cannot be read is `unreadable`, with no error.
      def document_of(zipped)
        xml = unzipped(Xml.text_of(zipped).to_s)
        root = Xml.root_of(xml, MAX_TAGS) if xml
        type, key, invoice, event = root ? read(root) : [:unreadable]
        ReceivedInvoice::Document.new(nsu: zipped.attributes["NSU"], schema: zipped.attributes["schema"], type:, xml:,
          key: (key if DocumentNumbers::NFE_KEY.match?(key.to_s)), invoice:, event:)
      end

      # The type of a document, the text of its key, its invoice and its event.
      def read(root)
        case (root.name if root.namespace == NFE)
        when "nfeProc" then [:invoice, *invoice_of(root)]
        when "resNFe"
          invoice = summary_of(SUMMARY_STATUS[text_at(root, "cSitNFe").to_s], tax_id_at(root), text_at(root, "xNome"), text_at(root, "dhEmi"), text_at(root, "vNF"))
          [:invoiceSummary, text_at(root, "chNFe"), invoice]
        when "procEventoNFe" then [:event, *event_of(root)]
        when "resEvento"
          event = event_summary_of(text_at(root, "tpEvento"), text_at(root, "nSeqEvento"), text_at(root, "xEvento"), text_at(root, "dhEvento"), text_at(root, "nProt"))
          [:eventSummary, text_at(root, "chNFe"), nil, event]
        else [:other]
        end
      end

      # The key and the invoice of an nfeProc.
      def invoice_of(root)
        info = Xml.element_at(root, NFE, "NFe", "infNFe")
        issuer = Xml.element_at(info, NFE, "emit")
        status = PROTOCOL_STATUS[text_at(root, "protNFe", "infProt", "cStat").to_s]
        [info&.attributes.to_h["Id"].to_s[/\ANFe(.*)/m, 1],
          summary_of(status, tax_id_at(issuer), text_at(issuer, "xNome"), text_at(info, "ide", "dhEmi"), text_at(info, "total", "ICMSTot", "vNF"))]
      end

      # The key of a procEventoNFe, no invoice, and its event.
      def event_of(root)
        info = Xml.element_at(root, NFE, "evento", "infEvento")
        # The protocol of the event itself: detEvento may have the one of the invoice.
        protocol = text_at(root, "retEvento", "infEvento", "nProt")
        event = event_summary_of(text_at(info, "tpEvento"), text_at(info, "nSeqEvento"), text_at(info, "detEvento", "descEvento"), text_at(info, "dhEvento"), protocol)
        [text_at(info, "chNFe"), nil, event]
      end

      # The fields of an invoice, or nil when one has no value (receivedInvoice.R9).
      def summary_of(status, issuer_tax_id, issuer_name, issued_at, total)
        return nil unless issuer_tax_id && issuer_name && issued_at && total

        ReceivedInvoice::InvoiceSummary.new(issuer_tax_id:, issuer_name:, issued_at:, total:, status:)
      end

      # The fields of an event, or nil when one has no value (receivedInvoice.R9).
      def event_summary_of(code, sequence, description, occurred_at, protocol)
        return nil unless code && sequence && description && occurred_at && protocol

        ReceivedInvoice::EventSummary.new(code:, sequence:, description:, occurred_at:, protocol:)
      end

      # The text at a path of NF-e elements, or nil when it is absent, empty or comes twice.
      def text_at(start, *path)
        element = Xml.element_at(start, NFE, *path)
        text = Xml.text_of(element) if element
        text unless text == ""
      end

      # The CNPJ or the CPF. A layout has one of them, so both is a field that comes twice.
      def tax_id_at(start)
        kinds = %w[CNPJ CPF].reject { |name| Xml.children_of(start, NFE, name).empty? }
        text_at(start, *kinds) if kinds.one?
      end

      # The text of a docZip, or nil for bad base64, gzip or UTF-8, or one too long.
      def unzipped(content)
        base64 = content.delete(" \t\r\n")
        # Ruby alone takes any text here, and its strict form refuses the bits left over that the rule allows.
        return nil unless BASE64.match?(base64) && (base64.length % 4).zero?

        Http.text(gunzipped(base64.unpack1("m").to_s))
      end

      # The text of a gzip of one or more members, or nil for a bad one. Zlib.gunzip is not used: it reads the first member
      # alone, and has no limit.
      def gunzipped(packed)
        text = "".b
        start = 0
        loop do
          start += member(packed, start, text) || (return nil)
          return text if start >= packed.bytesize
        end
      end

      # Adds the text of the member at `start` and gives its length, or nil. It stops at the limit, before a gzip bomb
      # fills the memory.
      def member(packed, start, text)
        zlib = Zlib::Inflate.new(GZIP)
        begin
          until zlib.finished?
            chunk = packed.byteslice(start + zlib.total_in, CHUNK).to_s
            return nil if chunk.empty?

            text << zlib.inflate(chunk)
            return nil if text.bytesize > MAX_DOCUMENT
          end
          zlib.total_in
        ensure
          # Without the reset, Ruby warns about a stream closed before its end.
          zlib.reset
          zlib.close
        end
      rescue Zlib::Error
        nil
      end
    end
  end
end
