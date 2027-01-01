# frozen_string_literal: true

module BrasilInterface
  # Câmara dos Deputados Dados Abertos API v2 client (camara.R1 to R10).
  module Camara
    DeputySummary = Data.define(:id, :name, :party, :uf, :legislature, :photo, :email)
    Deputy = Data.define(:id, :name, :civil_name, :party, :uf, :legislature, :status, :email,
      :photo, :education, :birth_uf, :birth_city, :website)
    BillSummary = Data.define(:id, :bill_type, :type_code, :number, :year, :summary, :presented_at)
    BillPage = Data.define(:items, :has_more)
    Bill = Data.define(:id, :bill_type, :type_code, :number, :year, :summary, :presented_at,
      :type_description, :detailed_summary, :keywords, :status, :status_body, :full_text)

    BASE_URL = "https://dadosabertos.camara.leg.br"
    MAX_ID = 9_007_199_254_740_991
    MIN_YEAR = 1900
    MAX_YEAR = 2199
    BILL_TYPE = /\A[A-Z]{1,10}\z/
    DEPUTY_SUMMARY_FIELDS = %w[id nome siglaPartido siglaUf idLegislatura urlFoto email].freeze
    DEPUTY_FIELDS = %w[id nomeCivil ultimoStatus escolaridade ufNascimento municipioNascimento urlWebsite].freeze
    DEPUTY_STATUS_FIELDS = %w[nome siglaPartido siglaUf idLegislatura situacao email urlFoto gabinete].freeze
    BILL_SUMMARY_FIELDS = %w[id siglaTipo codTipo numero ano ementa dataApresentacao].freeze
    BILL_FIELDS = %w[descricaoTipo ementaDetalhada keywords statusProposicao urlInteiroTeor].freeze

    module_function

    def list_deputies(uf, base_url: BASE_URL, timeout: Apis::Http::DEFAULT_TIMEOUT, user_agent: Apis::Http::USER_AGENT)
      fn = "camara.listDeputies"
      client = Apis::Http.client(fn, BASE_URL, base_url:, timeout:, user_agent:)
      code = Apis::Text.uf_of(fn, uf)
      reply = Apis::Http.get(client, "/api/v2/deputados?siglaUf=#{code}&itens=100&ordem=ASC&ordenarPor=nome")
      raise ApiError.new(:not_found, fn, "camara.R8", "#{fn}: HTTP 404") if reply.status == 404

      Apis::Item.array_of(fn, dados_of(fn, reply.text, client.number_key)).map { |raw| deputy_summary_of(fn, raw, client.number_key) }
    end

    def get_deputy(deputy_id, base_url: BASE_URL, timeout: Apis::Http::DEFAULT_TIMEOUT, user_agent: Apis::Http::USER_AGENT)
      fn = "camara.getDeputy"
      client = Apis::Http.client(fn, BASE_URL, base_url:, timeout:, user_agent:)
      id = check_int_arg(fn, "deputyId", deputy_id, 1, MAX_ID, "camara.R2")
      reply = Apis::Http.get(client, "/api/v2/deputados/#{id}")
      return nil if reply.status == 404

      deputy_of(fn, dados_of(fn, reply.text, client.number_key), client.number_key)
    end

    def list_bills(bill_type, year, page = 1, base_url: BASE_URL, timeout: Apis::Http::DEFAULT_TIMEOUT, user_agent: Apis::Http::USER_AGENT)
      fn = "camara.listBills"
      client = Apis::Http.client(fn, BASE_URL, base_url:, timeout:, user_agent:)
      kind = bill_type_of(fn, bill_type)
      valid_year = check_int_arg(fn, "year", year, MIN_YEAR, MAX_YEAR, "camara.R3")
      valid_page = page_arg(fn, page)
      path = "/api/v2/proposicoes?siglaTipo=#{kind}&ano=#{valid_year}&pagina=#{valid_page}&itens=100&ordem=ASC&ordenarPor=id"
      reply = Apis::Http.get(client, path)
      raise ApiError.new(:not_found, fn, "camara.R8", "#{fn}: HTTP 404") if reply.status == 404

      body = Apis::Http.json_of(reply.text, number_key: client.number_key)
      raise Apis::Http.mismatch(fn) unless body.is_a?(Hash) && body.key?("dados")

      items = Apis::Item.array_of(fn, body["dados"]).map { |raw| bill_summary_of(fn, raw, client.number_key) }
      BillPage.new(items:, has_more: has_next_link?(fn, body))
    end

    def get_bill(bill_id, base_url: BASE_URL, timeout: Apis::Http::DEFAULT_TIMEOUT, user_agent: Apis::Http::USER_AGENT)
      fn = "camara.getBill"
      client = Apis::Http.client(fn, BASE_URL, base_url:, timeout:, user_agent:)
      id = check_int_arg(fn, "billId", bill_id, 1, MAX_ID, "camara.R2")
      reply = Apis::Http.get(client, "/api/v2/proposicoes/#{id}")
      return nil if reply.status == 404

      bill_of(fn, dados_of(fn, reply.text, client.number_key), client.number_key)
    end

    def page_arg(fn, value)
      raise ApiError.new(:invalid_input, fn, "camara.R3", "#{fn}: page must be an integer", field: "page") unless value.is_a?(Integer)

      check_int_arg(fn, "page", value, 1, MAX_ID, "camara.R3")
    end

    def has_next_link?(fn, body)
      raise Apis::Http.mismatch(fn) unless body.key?("links") && body["links"].is_a?(Array)

      has_next = false
      body["links"].each do |entry|
        raise Apis::Http.mismatch(fn) unless entry.is_a?(Hash) && entry["rel"].is_a?(String)

        has_next = true if entry["rel"] == "next"
      end
      has_next
    end

    def check_int_arg(fn, field, value, lo, hi, rule)
      unless value.is_a?(Integer) && value >= lo && value <= hi
        raise ApiError.bad_argument(fn, field, rule, "#{field} is out of range")
      end

      value
    end

    def bill_type_of(fn, value)
      raise ApiError.bad_argument(fn, "billType", "camara.R3", "billType is over 256 code points") unless Apis::Text.within_cap?(value)
      raise ApiError.new(:invalid_input, fn, "camara.R3", "#{fn}: billType is not valid text", field: "billType") if Apis::Http.text(value).nil?

      code = Apis::Text.trimmed(value).tr("a-z", "A-Z")
      raise ApiError.bad_argument(fn, "billType", "camara.R3", "billType must be 1 to 10 ASCII letters") unless BILL_TYPE.match?(code)

      code
    end

    def dados_of(fn, text, number_key)
      body = Apis::Http.json_of(text, number_key:)
      raise Apis::Http.mismatch(fn) unless body.is_a?(Hash) && body.key?("dados")

      body["dados"]
    end

    # A whole number from lo to 2^53 - 1, from the text of the JSON number, so 144.0 is 144 (DEC-585).
    def req_int(fn, row, key, lo)
      text = row.decimal(key)
      raise Apis::Http.mismatch(fn) unless text.match?(/\A[0-9]+\z/) && text.to_i.between?(lo, MAX_ID)

      text.to_i
    end

    def deputy_summary_of(fn, raw, number_key)
      raise Apis::Http.mismatch(fn) unless raw.is_a?(Hash) && DEPUTY_SUMMARY_FIELDS.all? { |k| raw.key?(k) }

      row = Apis::Item.new(fn, raw, number_key)
      DeputySummary.new(id: req_int(fn, row, "id", 1), name: row.text("nome"), party: row.text("siglaPartido"),
        uf: row.text("siglaUf"), legislature: req_int(fn, row, "idLegislatura", 0),
        photo: row.opt_text("urlFoto"), email: row.opt_text("email"))
    end

    def deputy_of(fn, raw, number_key)
      raise Apis::Http.mismatch(fn) unless raw.is_a?(Hash) && DEPUTY_FIELDS.all? { |k| raw.key?(k) }

      status_raw = raw["ultimoStatus"]
      raise Apis::Http.mismatch(fn) unless status_raw.is_a?(Hash) && DEPUTY_STATUS_FIELDS.all? { |k| status_raw.key?(k) }

      row = Apis::Item.new(fn, raw, number_key)
      st = row.item("ultimoStatus")
      email = st.opt_text("email")
      cabinet = st.item("gabinete") unless status_raw["gabinete"].nil?
      email = cabinet.opt_text("email") if email.nil? && cabinet
      Deputy.new(id: req_int(fn, row, "id", 1), name: st.text("nome"), civil_name: row.text("nomeCivil"),
        party: st.text("siglaPartido"), uf: st.text("siglaUf"), legislature: req_int(fn, st, "idLegislatura", 0),
        status: st.opt_text("situacao"), email:, photo: st.opt_text("urlFoto"),
        education: row.opt_text("escolaridade"), birth_uf: row.opt_text("ufNascimento"),
        birth_city: row.opt_text("municipioNascimento"), website: row.opt_text("urlWebsite"))
    end

    def bill_summary_of(fn, raw, number_key)
      raise Apis::Http.mismatch(fn) unless raw.is_a?(Hash) && BILL_SUMMARY_FIELDS.all? { |k| raw.key?(k) }

      row = Apis::Item.new(fn, raw, number_key)
      BillSummary.new(id: req_int(fn, row, "id", 1), bill_type: row.text("siglaTipo"),
        type_code: req_int(fn, row, "codTipo", 0), number: req_int(fn, row, "numero", 0),
        year: req_int(fn, row, "ano", 0), summary: row.text("ementa"), presented_at: row.opt_text("dataApresentacao"))
    end

    def bill_of(fn, raw, number_key)
      raise Apis::Http.mismatch(fn) unless raw.is_a?(Hash) && BILL_SUMMARY_FIELDS.all? { |k| raw.key?(k) } && BILL_FIELDS.all? { |k| raw.key?(k) }

      row = Apis::Item.new(fn, raw, number_key)
      unless raw["statusProposicao"].nil?
        proc_item = row.item("statusProposicao")
        status = proc_item.opt_text("descricaoSituacao")
        status_body = proc_item.opt_text("siglaOrgao")
      end
      Bill.new(id: req_int(fn, row, "id", 1), bill_type: row.text("siglaTipo"),
        type_code: req_int(fn, row, "codTipo", 0), number: req_int(fn, row, "numero", 0),
        year: req_int(fn, row, "ano", 0), summary: row.text("ementa"), presented_at: row.opt_text("dataApresentacao"),
        type_description: row.opt_text("descricaoTipo"), detailed_summary: row.opt_text("ementaDetalhada"),
        keywords: row.opt_text("keywords"), status:, status_body:, full_text: row.opt_text("urlInteiroTeor"))
    end

    private_class_method :page_arg, :has_next_link?, :check_int_arg, :bill_type_of, :dados_of, :req_int,
      :deputy_summary_of, :deputy_of, :bill_summary_of, :bill_of
    private_constant :BASE_URL, :MAX_ID, :MIN_YEAR, :MAX_YEAR, :BILL_TYPE,
      :DEPUTY_SUMMARY_FIELDS, :DEPUTY_FIELDS, :DEPUTY_STATUS_FIELDS, :BILL_SUMMARY_FIELDS, :BILL_FIELDS
  end
end
