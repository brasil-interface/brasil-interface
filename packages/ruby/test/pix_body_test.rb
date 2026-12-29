# frozen_string_literal: true

require "test_helper"

# The strict reader of the JSON bodies, reached through getPayments.
class PixBodyTest < Minitest::Test
  PIX = BrasilInterface::PixPayment
  NOT_JSON = ["{} // x", "{} /* x */", '{"a":NaN}', '{"a":Infinity}', '{"a":1,}', "{} {}", "{'a':1}", "", "[]", "1",
    "{\"a\":\"\xff\"}", nil].freeze

  def test_text_that_is_not_strict_json_object_is_invalid_input
    NOT_JSON.each do |body|
      assert_error(:invalid_input, "pixPayment.getPayments", "pixPayment.R5") { PIX.get_payments(body) }
    end
  end

  def test_a_slash_inside_a_string_is_text
    body = %({"pix":[{"endToEndId":"E1/2","valor":"1.00","horario":"x"}]})

    assert_equal ["E1/2"], PIX.get_payments(body).map(&:end_to_end_id)
  end

  def test_a_body_is_read_up_to_a_million_code_points
    start = '{"pix":[],"x":"'
    body = %(#{start}#{"😀" * (1_000_000 - start.length - 2)}"})

    assert_equal [], PIX.get_payments(body)
    assert_error(:invalid_input, "pixPayment.getPayments", "pixPayment.R5") { PIX.get_payments("#{body} ") }
  end

  def test_nesting_is_read_up_to_64_levels
    deep = ->(levels) { %({"pix":[],"x":#{"[" * (levels - 1)}#{"]" * (levels - 1)}}) }

    assert_equal [], PIX.get_payments(deep.call(64))
    assert_error(:invalid_input, "pixPayment.getPayments", "pixPayment.R5") { PIX.get_payments(deep.call(65)) }
  end
end
