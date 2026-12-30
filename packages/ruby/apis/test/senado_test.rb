# frozen_string_literal: true

require "test_helper"
require_relative "support"
require "brasil_interface/apis"

# The Senado client: error shapes that the replay fixtures do not reach.
class ApisSenadoTest < Minitest::Test
  include ApisSupport

  def test_non_object_reply_is_upstream
    with_reply(ok("[]")) do |_seen|
      error = assert_raises(BrasilInterface::ApiError) { BrasilInterface::Senado.list_senators }
      assert_equal :upstream, error.kind
    end
  end

  def test_non_string_optional_field_is_upstream
    body = '{"DetalheParlamentar":{"Parlamentar":{"IdentificacaoParlamentar":' \
      '{"CodigoParlamentar":"5672","NomeParlamentar":"Alan Rick",' \
      '"NomeCompletoParlamentar":"Alan Rick Miranda","SexoParlamentar":"Masculino",' \
      '"UfParlamentar":"AC","EmailParlamentar":123}}}}'
    with_reply(ok(body)) do |_seen|
      error = assert_raises(BrasilInterface::ApiError) { BrasilInterface::Senado.get_senator(5672) }
      assert_equal :upstream, error.kind
    end
  end
end
