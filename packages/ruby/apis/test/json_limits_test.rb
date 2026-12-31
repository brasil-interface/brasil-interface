# frozen_string_literal: true

require "test_helper"
require "brasil_interface/apis"

# The checks of a JSON body before it is parsed (DEC-800, DEC-801).
class ApisJsonLimitsTest < Minitest::Test
  # Each body, and whether it may be parsed.
  BODIES = [
    ["[" * 100 + "]" * 100, true],
    ["[" * 101 + "]" * 101, false],
    ["{\"a\":" * 101 + "1" + "}" * 101, false],
    ["[" + "[]," * 101 + "1]", true],
    ["[\"" + "[" * 101 + "\"]", true],
    ["[\"\\\"" + "[" * 101 + "\\\\\"]", true],
    ["[" + "9" * 10000 + "]", true],
    ["[" + "9" * 10001 + "]", false],
    ["9" * 10001, false],
    ["[\"" + "9" * 10001 + "\"]", true],
    ["[\"" + "9" * 10001 + "\"," + "9" * 10001 + "]", false],
    ["[" + "9" * 10001 + ",\"a\"]", false],
    ["[\"\\ud83d\\uDE00\"]", true],
    ["[\"\\\\ud800\"]", true],
    ["[\"\\uD7ff\"]", true],
    ["[\"\\ud800\"]", false],
    ["[\"\\uDC00\"]", false],
    ["[\"\\ude00\\ud83d\"]", false],
    ["[\"\\ud83dx\"]", false],
    ["[\"\\uD83D\\u0041\"]", false],
    ["[\"\\n\\ud83d\\ud83d\"]", false],
    ["\"abc", true],
    ["\"abc\\", true],
    ["", true]
  ].freeze

  def test_a_body_is_readable_within_the_limits_and_with_no_lone_surrogate
    BODIES.each do |body, readable|
      assert_equal readable, BrasilInterface::Apis::JsonLimits.readable?(body), body[0, 40]
    end
  end

  def test_the_limit_counts_the_levels_the_reply_wrote
    body = "[" * 100 + "1.5" + "]" * 100

    refute_nil BrasilInterface::Apis::Http.json_of(body, number_key: "k")
    assert_nil BrasilInterface::Apis::Http.json_of("[#{body}]", number_key: "k")
  end
end
