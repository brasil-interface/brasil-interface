# frozen_string_literal: true

module BrasilInterface
  # The invoices (NF-e) and events the tax authority keeps for a company (receivedInvoice.R1 to R10). They come from
  # `NFeDistribuicaoDFe`, which needs the company's own ICP-Brasil certificate.
  #
  # `certificate_pem` is the certificate of the company or person in PEM, then any others of its chain, and
  # `private_key_pem` its key, not encrypted: keep it as you keep a password. `tax_id` is the CNPJ, letters included, or
  # the CPF to read for. `environment` is :production or :test, and `state_code` the IBGE code of a state, e.g. "35".
  #
  # `base_url` is only for a fake server, `https://127.0.0.1:<port>/`, and needs `server_ca_pem`, the only root trusted
  # for it.
  module ReceivedInvoice
    # The answer of list_since (receivedInvoice.R7): at most 50 `documents`, in the order sent. Keep `last_nsu`, and send
    # it as the next `after_nsu`. When `has_more` is false, wait one hour before the next call: an earlier one blocks the CNPJ.
    Page = Data.define(:documents, :last_nsu, :max_nsu, :has_more)

    # One document (receivedInvoice.R8, receivedInvoice.R9). Its XML signature is not checked. `type` is :invoice,
    # :invoiceSummary, :event, :eventSummary, :other, or :unreadable for one that could not be read; its NSU still counts.
    # `xml` is the text as sent, to store, or nil for bad base64, gzip or UTF-8, or a text over 1 MiB. `invoice` or `event`
    # is nil when a field of it, `status` apart, is absent, empty or comes twice.
    Document = Data.define(:nsu, :schema, :type, :xml, :key, :invoice, :event)

    # The main fields of an invoice, as sent. `status` is :authorized, :denied or :cancelled, or nil when the document does
    # not say one of them.
    InvoiceSummary = Data.define(:issuer_tax_id, :issuer_name, :issued_at, :total, :status)

    # The main fields of an event, as sent.
    EventSummary = Data.define(:code, :sequence, :description, :occurred_at, :protocol)

    # The address and the `tpAmb` of each environment (receivedInvoice.R1).
    ENVIRONMENTS = {
      production: ["https://www1.nfe.fazenda.gov.br", "1"],
      test: ["https://hom1.nfe.fazenda.gov.br", "2"]
    }.freeze
    PATH = "/NFeDistribuicaoDFe/NFeDistribuicaoDFe.asmx"
    FAKE_SERVER = %r{\Ahttps://127\.0\.0\.1:[0-9]+\z}
    SOAP = "http://schemas.xmlsoap.org/soap/envelope/"
    WSDL = "http://www.portalfiscal.inf.br/nfe/wsdl/NFeDistribuicaoDFe"
    NFE = Apis::ReceivedDocuments::NFE
    HEADERS = {
      "accept" => "text/xml",
      "content-type" => "text/xml; charset=utf-8",
      # SOAP 1.1, section 6.1.1, wants this header.
      "soapaction" => %("#{WSDL}/nfeDistDFeInteresse")
    }.freeze
    STATE = /\A(?:1[1-7]|2[1-9]|3[1235]|4[123]|5[0123])\z/
    NSU = /\A[0-9]{1,15}\z/
    # An NSU of the reply, with the XML spaces around it.
    SENT_NSU = /\A[ \t\r\n]*([0-9]{1,15})[ \t\r\n]*\z/
    PAGE_SIZE = 50
    MAX_REPLY = 16 * Apis::Http::MEBIBYTE
    HOUR = 3600
    AUTH = /\A(?:28[0-6]|47[23]|593)\z/
    BAD_KEY = /\A(?:236|61[4-9]|632|64[01]|65[34])\z/
    # What a reply has at most once, with cStat and what is around it (receivedInvoice.R6).
    ONCE = %w[ultNSU maxNSU loteDistDFeInt].freeze

    module_function

    # The next documents after an NSU, at most 50.
    #
    # Keep `last_nsu` and send it as the next `after_nsu`. When `has_more` is false, wait one hour: a call before that, or
    # out of order, blocks the CNPJ for one hour, and each call during the block starts the hour again. After 60 days
    # without a call for a CPF or a base CNPJ (its first 8 characters) the service stops giving it NSU, and what comes
    # until the next call never gets one (receivedInvoice.R7).
    def list_since(certificate_pem:, private_key_pem:, tax_id:, after_nsu: "0", environment: :production, state_code: nil,
      base_url: nil, server_ca_pem: nil, timeout: Apis::Http::DEFAULT_TIMEOUT, user_agent: Apis::Http::USER_AGENT)
      fn = "receivedInvoice.listSince"
      client, store = options_of(fn, base_url, server_ca_pem, timeout, user_agent)
      answer, documents = ask(client, store, "afterNsu", certificate_pem:, private_key_pem:, tax_id:, environment:, state_code:) do
        "<distNSU><ultNSU>#{nsu_of(fn, "afterNsu", after_nsu.nil? ? "0" : after_nsu)}</ultNSU></distNSU>"
      end
      last_nsu = position_at(answer, "ultNSU")
      max_nsu = position_at(answer, "maxNSU")
      raise bad_shape(fn) unless last_nsu && max_nsu

      # Only a 138 has documents: after a 137 the caller waits, whatever its numbers.
      Page.new(documents:, last_nsu:, max_nsu:, has_more: documents.any? && last_nsu.to_i < max_nsu.to_i)
    end

    # The document of one NSU, or nil.
    #
    # The service allows 20 calls an hour: count the ones of get_by_nsu and get_by_key together (receivedInvoice.R7).
    def get_by_nsu(certificate_pem:, private_key_pem:, tax_id:, nsu:, environment: :production, state_code: nil,
      base_url: nil, server_ca_pem: nil, timeout: Apis::Http::DEFAULT_TIMEOUT, user_agent: Apis::Http::USER_AGENT)
      fn = "receivedInvoice.getByNsu"
      client, store = options_of(fn, base_url, server_ca_pem, timeout, user_agent)
      asked = ""
      _, documents = ask(client, store, "nsu", certificate_pem:, private_key_pem:, tax_id:, environment:, state_code:) do
        asked = nsu_of(fn, "nsu", nsu)
        "<consNSU><NSU>#{asked}</NSU></consNSU>"
      end
      document = documents.first
      found = document&.nsu
      # Compared as numbers, with no limit of digits.
      raise bad_shape(fn) if found && !(/\A[0-9]+\z/.match?(found) && found.sub(/\A0+/, "") == asked.sub(/\A0+/, ""))

      document
    end

    # The invoice of one key, or nil.
    #
    # The service allows 20 calls an hour: count the ones of get_by_nsu and get_by_key together (receivedInvoice.R7).
    def get_by_key(certificate_pem:, private_key_pem:, tax_id:, key:, environment: :production, state_code: nil,
      base_url: nil, server_ca_pem: nil, timeout: Apis::Http::DEFAULT_TIMEOUT, user_agent: Apis::Http::USER_AGENT)
      fn = "receivedInvoice.getByKey"
      client, store = options_of(fn, base_url, server_ca_pem, timeout, user_agent)
      asked = ""
      _, documents = ask(client, store, "key", certificate_pem:, private_key_pem:, tax_id:, environment:, state_code:) do
        asked = key_of(fn, key)
        "<consChNFe><chNFe>#{asked}</chNFe></consChNFe>"
      end
      document = documents.first
      raise bad_shape(fn) if document&.key && document.key != asked

      document
    end

    # The client, and the roots of the fake server when it is the one to ask (receivedInvoice.R1).
    def options_of(fn, base_url, server_ca_pem, timeout, user_agent)
      # Without base_url the address is the one of the environment, a field, checked after these.
      client = Apis::Http.client(fn, ENVIRONMENTS[:production].first, base_url:, timeout:, user_agent:)
      if base_url && !(base_url.end_with?("/") && FAKE_SERVER.match?(client.base_url))
        raise ApiError.bad_argument(fn, "baseUrl", "receivedInvoice.R1", "baseUrl must be https://127.0.0.1:<port>/")
      end
      if base_url.nil? != server_ca_pem.nil?
        raise ApiError.bad_argument(fn, "serverCaPem", "receivedInvoice.R1", "baseUrl and serverCaPem go together")
      end

      [client, (Apis::ClientCertificate.store_of(fn, server_ca_pem) unless base_url.nil?)]
    end

    # Checks the fields in their order, sends one query and reads the reply (receivedInvoice.R3, R4, R6). The block checks
    # the field of the function and gives its element. Gives the retDistDFeInt and its documents: none for 137 and 217.
    def ask(client, store, field, certificate_pem:, private_key_pem:, tax_id:, environment:, state_code:)
      fn = client.fn
      certificates = Apis::ClientCertificate.certificates_of(fn, "certificatePem", "receivedInvoice.R2", certificate_pem)
      key = Apis::ClientCertificate.key_of(fn, private_key_pem)
      company = tax_id_xml(fn, tax_id)
      asked = yield
      root, code = ENVIRONMENTS[environment.nil? ? :production : environment]
      raise ApiError.bad_argument(fn, "environment", "receivedInvoice.R1", "environment must be :production or :test") if root.nil?

      state = state_xml(fn, state_code)
      # It needs two fields, so it comes after all of them (C-SIG-12).
      tls = Apis::ClientCertificate.tls_options(fn, certificates, key, store)
      client = client.with(base_url: root) if store.nil?
      # Every value here has passed a pattern of digits and capital letters: none needs an escape.
      body = %(<?xml version="1.0" encoding="utf-8"?><soap:Envelope xmlns:soap="#{SOAP}"><soap:Body>) +
        %(<nfeDistDFeInteresse xmlns="#{WSDL}"><nfeDadosMsg><distDFeInt xmlns="#{NFE}" versao="1.01">) +
        "<tpAmb>#{code}</tpAmb>#{state}#{company}#{asked}</distDFeInt></nfeDadosMsg></nfeDistDFeInteresse></soap:Body></soap:Envelope>"
      reply = send_once(client, body, tls)
      raise upstream(fn, "HTTP #{reply.status}") unless reply.status == 200

      read(fn, field, reply.text)
    end

    # One request, never sent again (receivedInvoice.R4).
    def send_once(client, body, tls)
      Apis::Http.fetch(client, PATH, body:, headers: HEADERS, max_body: MAX_REPLY, tls:)
    rescue ApiError => e
      # A new error: the cause of the first can hold part of the reply (receivedInvoice.R10), and Ruby does not take it off.
      raise ApiError.new(e.kind, e.function, e.rule, e.message, retry_after: e.retry_after), cause: nil
    end

    # The answer in a SOAP reply and its documents, or its error (receivedInvoice.R5, R6).
    def read(fn, field, text)
      root = Apis::Xml.root_of(text)
      raise bad_shape(fn) unless root && root.name == "Envelope" && root.namespace == SOAP

      result = Apis::Xml.element_at(Apis::Xml.element_at(root, SOAP, "Body"), WSDL, "nfeDistDFeInteresseResponse", "nfeDistDFeInteresseResult")
      answer = Apis::Xml.element_at(result, NFE, "retDistDFeInt")
      status = Apis::ReceivedDocuments.text_at(answer, "cStat").to_s
      raise bad_shape(fn) unless answer && /\A[0-9]{3}\z/.match?(status)
      # A 656 counts whatever else is wrong: the caller must wait.
      raise bad_shape(fn) if status != "656" && ONCE.any? { |name| Apis::Xml.children_of(answer, NFE, name).length > 1 }
      # A list has no "none", and it sends no key, so a 217 there is no answer to it.
      return [answer, []] if status == "137" || (status == "217" && field != "afterNsu")
      # A caller who lost the position starts again from the one of a 656 (NT, 3.11.4.1).
      raise refusal(fn, field, status, (position_at(answer, "ultNSU") if field == "afterNsu")) if status != "138"

      batch = Apis::Xml.element_at(answer, NFE, "loteDistDFeInt")
      zipped = Apis::Xml.children_of(batch, NFE, "docZip")
      raise bad_shape(fn) unless zipped.length.between?(1, (field == "afterNsu") ? PAGE_SIZE : 1)

      [answer, zipped.map { |each| Apis::ReceivedDocuments.document_of(each) }]
    end

    # The error of a cStat, in our own words: the ones of the server may quote the request (receivedInvoice.R6).
    def refusal(fn, field, status, last)
      case status
      when "656"
        known = "; the last NSU is #{last}" if last
        ApiError.new(:rate_limited, fn, "receivedInvoice.R6", "#{fn}: cStat 656: too many queries, wait one hour#{known}", retry_after: HOUR)
      when AUTH then ApiError.new(:auth, fn, "receivedInvoice.R6", "#{fn}: cStat #{status}: the certificate was refused")
      when "489", "490" then bad_input(fn, "taxId", "receivedInvoice.R6", "cStat #{status}: the taxId was refused")
      else
        # A code about an argument that the function does not have is no answer to it.
        if status == "589" && field != "key"
          bad_input(fn, field, "receivedInvoice.R6", "cStat 589: the NSU is over the last one")
        elsif field == "key" && BAD_KEY.match?(status)
          bad_input(fn, field, "receivedInvoice.R6", "cStat #{status}: no invoice is given for this key")
        else
          upstream(fn, "cStat #{status}: the query was refused")
        end
      end
    end

    def bad_input(fn, field, rule, what)
      ApiError.new(:invalid_input, fn, rule, "#{fn}: #{what}", field:)
    end

    def upstream(fn, what)
      ApiError.new(:upstream, fn, "receivedInvoice.R6", "#{fn}: #{what}")
    end

    def bad_shape(fn)
      upstream(fn, "the reply does not have the expected shape")
    end

    # The CNPJ or CPF element (receivedInvoice.R3).
    def tax_id_xml(fn, tax_id)
      cnpj = Apis::DocumentNumbers.cnpj_of(tax_id)
      # The check digits of an all-zero CNPJ are right, but no company has it.
      return "<CNPJ>#{cnpj}</CNPJ>" if cnpj && cnpj != "00000000000000"

      cpf = Apis::DocumentNumbers.cpf_of(tax_id)
      raise bad_input(fn, "taxId", "receivedInvoice.R3", "taxId is not a valid CNPJ or CPF") if cpf.nil?

      "<CPF>#{cpf}</CPF>"
    end

    # The cUFAutor element, or nothing without a state (receivedInvoice.R3).
    def state_xml(fn, state_code)
      return "" if state_code.nil?

      state = Apis::Http.text(state_code).to_s
      raise ApiError.bad_argument(fn, "stateCode", "receivedInvoice.R3", "stateCode must be the IBGE code of a state") unless STATE.match?(state)

      "<cUFAutor>#{state}</cUFAutor>"
    end

    # An NSU with its 15 digits (receivedInvoice.R3).
    def nsu_of(fn, field, value)
      nsu = Apis::Http.text(value).to_s
      raise ApiError.bad_argument(fn, field, "receivedInvoice.R3", "#{field} must be text of 1 to 15 digits") unless NSU.match?(nsu)

      nsu.rjust(15, "0")
    end

    # An NF-e key of model 55 (receivedInvoice.R3).
    def key_of(fn, value)
      key = Apis::DocumentNumbers.nfe_key_of(value)
      raise bad_input(fn, "key", "receivedInvoice.R3", "key is not a valid key of model 55") unless key && key[20, 2] == "55"

      key
    end

    # An NSU of the reply without the spaces around it, or nil (receivedInvoice.R6).
    def position_at(answer, name)
      Apis::ReceivedDocuments.text_at(answer, name).to_s[SENT_NSU, 1]
    end

    private_class_method :options_of, :ask, :send_once, :read, :refusal, :bad_input, :upstream, :bad_shape, :tax_id_xml,
      :state_xml, :nsu_of, :key_of, :position_at
    private_constant :ENVIRONMENTS, :PATH, :FAKE_SERVER, :SOAP, :WSDL, :NFE, :HEADERS, :STATE, :NSU, :SENT_NSU, :PAGE_SIZE,
      :MAX_REPLY, :HOUR, :AUTH, :BAD_KEY, :ONCE
  end
end
