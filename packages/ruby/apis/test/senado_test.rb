# frozen_string_literal: true

require "test_helper"
require_relative "support"
require "brasil_interface/apis"

# Senado reply-shape checks using the transport seam (senado.R5, senado.R7).
class ApisSenadoTest < Minitest::Test
  include ApisSupport

  def test_non_object_list_reply_is_upstream
    with_reply(ok("[]")) do
      error = assert_raises(BrasilInterface::ApiError) do
        BrasilInterface::Senado.list_senators(base_url: "https://senado.example")
      end
      assert_equal :upstream, error.kind
    end
  end

  def test_non_string_optional_email_is_upstream
    bad_email = '{"DetalheParlamentar":{"Parlamentar":{"IdentificacaoParlamentar":' \
      '{"CodigoParlamentar":"5672","NomeParlamentar":"Alan Rick",' \
      '"NomeCompletoParlamentar":"Alan Rick Miranda","SexoParlamentar":"Masculino",' \
      '"UfParlamentar":"AC","EmailParlamentar":123}}}}'
    with_reply(ok(bad_email)) do
      error = assert_raises(BrasilInterface::ApiError) do
        BrasilInterface::Senado.get_senator(5672, base_url: "https://senado.example")
      end
      assert_equal :upstream, error.kind
    end
  end

  def test_invalid_matter_id_is_upstream
    bad_id = '[{"id":0,"codigoMateria":160000,"identificacao":"PL 1","tramitando":"Sim"}]'
    with_reply(ok(bad_id)) do
      error = assert_raises(BrasilInterface::ApiError) do
        BrasilInterface::Senado.get_matter(160_000, base_url: "https://senado.example")
      end
      assert_equal :upstream, error.kind
    end
  end
end
