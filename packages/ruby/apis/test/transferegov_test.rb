# frozen_string_literal: true

require "test_helper"
require_relative "support"
require "brasil_interface/apis"

# The TransfereGov client: query validation branches not reached by replay fixtures.
class ApisTransferegovTest < Minitest::Test
  include ApisSupport

  def test_whole_float_year_and_page
    requests = with_reply(ok("[]")) do |seen|
      page = BrasilInterface::Transferegov.list_action_plans(
        BrasilInterface::Transferegov::ActionPlanQuery.new(year: 2024.0, beneficiary_cnpj: nil, page: 1.0)
      )

      assert_empty page.items
      refute page.has_more
      seen
    end

    assert_equal 1, requests.length
  end

  def test_non_integer_year_and_invalid_utf8_cnpj
    [
      [BrasilInterface::Transferegov::ActionPlanQuery.new(year: 2024.5, beneficiary_cnpj: nil, page: nil), "year"],
      [BrasilInterface::Transferegov::ActionPlanQuery.new(year: "2024", beneficiary_cnpj: nil, page: nil), "year"],
      [BrasilInterface::Transferegov::ActionPlanQuery.new(year: nil, beneficiary_cnpj: "12\xED\xA0\x8034", page: nil), "beneficiaryCnpj"]
    ].each do |query, field|
      error = assert_raises(BrasilInterface::ApiError) do
        BrasilInterface::Transferegov.list_action_plans(query)
      end

      assert_equal [:invalid_argument, "transferegov.listActionPlans", "transferegov.R1", field],
        [error.kind, error.function, error.rule, error.field]
    end
  end
end
