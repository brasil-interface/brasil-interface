# frozen_string_literal: true

module BrasilInterface
  # Senado Federal Open Data API client (senado.R1 to R10).
  module Senado
    # Public identification details of a senator (senado.R5, senado.R6, DEC-512).
    Senator = Data.define(:code, :name, :full_name, :gender, :party, :uf, :photo_url, :page_url, :email)
    # Identification and basic details of a legislative matter (senado.R7).
    Matter = Data.define(:code, :identification, :subtype, :subtype_description, :number, :year, :in_progress,
      :summary, :author, :presented_on)

    BASE_URL = "https://legis.senado.leg.br"
    MAX_CODE = 9_007_199_254_740_991 # 2^53 - 1 (senado.R1, DEC-512)

    module_function

    # List senators currently in office (senado.R2, senado.R5).
    def list_senators(base_url: BASE_URL, timeout: Apis::Http::DEFAULT_TIMEOUT, user_agent: Apis::Http::USER_AGENT)
      fn = "senado.listSenators"
      client = Apis::Http.client(fn, BASE_URL, base_url:, timeout:, user_agent:)
      reply = Apis::Http.get(client, "/dadosabertos/senador/lista/atual.json")
      raise ApiError.new(:not_found, fn, "senado.R8", "#{fn}: HTTP 404") if reply.status == 404

      body = hash_of(fn, Apis::Http.json_of(reply.text))
      root = hash_of(fn, body["ListaParlamentarEmExercicio"])
      ps = hash_of(fn, root["Parlamentares"])
      Apis::Item.array_of(fn, ps["Parlamentar"]).map { |item| senator_of(fn, item) }
    end

    # Look up a senator by numeric code; returns nil when absent on HTTP 200 (DEC-511).
    def get_senator(code, base_url: BASE_URL, timeout: Apis::Http::DEFAULT_TIMEOUT, user_agent: Apis::Http::USER_AGENT)
      fn = "senado.getSenator"
      client = Apis::Http.client(fn, BASE_URL, base_url:, timeout:, user_agent:)
      id = code_of(fn, code)
      reply = Apis::Http.get(client, "/dadosabertos/senador/#{id}.json")
      raise ApiError.new(:not_found, fn, "senado.R8", "#{fn}: HTTP 404") if reply.status == 404

      body = hash_of(fn, Apis::Http.json_of(reply.text))
      det = hash_of(fn, body["DetalheParlamentar"])
      parl = det["Parlamentar"]
      parl.nil? ? nil : senator_of(fn, parl)
    end

    # Look up a legislative matter by numeric code; returns nil when absent on HTTP 200 (DEC-511).
    def get_matter(code, base_url: BASE_URL, timeout: Apis::Http::DEFAULT_TIMEOUT, user_agent: Apis::Http::USER_AGENT)
      fn = "senado.getMatter"
      client = Apis::Http.client(fn, BASE_URL, base_url:, timeout:, user_agent:)
      id = code_of(fn, code)
      reply = Apis::Http.get(client, "/dadosabertos/materia/#{id}.json")
      raise ApiError.new(:not_found, fn, "senado.R8", "#{fn}: HTTP 404") if reply.status == 404

      body = hash_of(fn, Apis::Http.json_of(reply.text))
      det = hash_of(fn, body["DetalheMateria"])
      mat = det["Materia"]
      mat.nil? ? nil : matter_of(fn, mat)
    end

    def code_of(fn, value)
      unless value.is_a?(Integer) && value >= 1 && value <= MAX_CODE
        raise ApiError.bad_argument(fn, "code", "senado.R1", "code must be an integer from 1 to 2^53 - 1")
      end

      value
    end

    def hash_of(fn, value)
      raise Apis::Http.mismatch(fn) unless value.is_a?(Hash)

      value
    end

    def req_str(fn, obj, key)
      value = obj[key]
      raise Apis::Http.mismatch(fn) unless value.is_a?(String)

      value
    end

    def opt_str(fn, obj, key)
      return nil if obj.nil?

      value = obj[key]
      return nil if value.nil?
      raise Apis::Http.mismatch(fn) unless value.is_a?(String)

      value
    end

    def opt_date(fn, obj, key)
      text = opt_str(fn, obj, key)
      return nil if text.nil?
      raise Apis::Http.mismatch(fn) if Apis::IsoDate.parse_day(text).nil?

      text
    end

    def senator_of(fn, holder)
      ip = hash_of(fn, hash_of(fn, holder)["IdentificacaoParlamentar"])
      Senator.new(code: req_str(fn, ip, "CodigoParlamentar"), name: req_str(fn, ip, "NomeParlamentar"),
        full_name: req_str(fn, ip, "NomeCompletoParlamentar"), gender: req_str(fn, ip, "SexoParlamentar"),
        party: opt_str(fn, ip, "SiglaPartidoParlamentar"), uf: req_str(fn, ip, "UfParlamentar"),
        photo_url: opt_str(fn, ip, "UrlFotoParlamentar"), page_url: opt_str(fn, ip, "UrlPaginaParlamentar"),
        email: opt_str(fn, ip, "EmailParlamentar"))
    end

    def matter_of(fn, raw)
      m = hash_of(fn, raw)
      im = hash_of(fn, m["IdentificacaoMateria"])
      db_raw = m["DadosBasicosMateria"]
      db = db_raw.nil? ? nil : hash_of(fn, db_raw)
      tram = req_str(fn, im, "IndicadorTramitando")
      in_progress = case tram
      when "Sim" then true
      when "Não" then false
      else raise Apis::Http.mismatch(fn)
      end
      Matter.new(code: req_str(fn, im, "CodigoMateria"), identification: req_str(fn, im, "DescricaoIdentificacaoMateria"),
        subtype: req_str(fn, im, "SiglaSubtipoMateria"), subtype_description: req_str(fn, im, "DescricaoSubtipoMateria"),
        number: req_str(fn, im, "NumeroMateria"), year: req_str(fn, im, "AnoMateria"), in_progress:,
        summary: opt_str(fn, db, "EmentaMateria"), author: opt_str(fn, db, "Autor"),
        presented_on: opt_date(fn, db, "DataApresentacao"))
    end

    private_class_method :code_of, :hash_of, :req_str, :opt_str, :opt_date, :senator_of, :matter_of
    private_constant :BASE_URL, :MAX_CODE
  end
end
