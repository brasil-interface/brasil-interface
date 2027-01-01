# Copyright 2023-2026 Pietro Bondioli
defmodule BrasilInterface.JsonLimitsTest do
  use ExUnit.Case, async: true

  alias BrasilInterface.Apis.Http
  alias BrasilInterface.Apis.JsonLimits

  # Each body, and whether it may be parsed (DEC-800, DEC-801).
  @bodies [
    {String.duplicate("[", 100) <> String.duplicate("]", 100), true},
    {String.duplicate("[", 101) <> String.duplicate("]", 101), false},
    {String.duplicate("{\"a\":", 101) <> "1" <> String.duplicate("}", 101), false},
    {"[" <> String.duplicate("[],", 101) <> "1]", true},
    {"[\"" <> String.duplicate("[", 101) <> "\"]", true},
    {"[\"\\\"" <> String.duplicate("[", 101) <> "\\\\\"]", true},
    {"[" <> String.duplicate("9", 10_000) <> "]", true},
    {"[" <> String.duplicate("9", 10_001) <> "]", false},
    {String.duplicate("9", 10_001), false},
    {"[\"" <> String.duplicate("9", 10_001) <> "\"]", true},
    {"[\"" <> String.duplicate("9", 10_001) <> "\"," <> String.duplicate("9", 10_001) <> "]",
     false},
    {"[" <> String.duplicate("9", 10_001) <> ",\"a\"]", false},
    {"[\"\\ud83d\\uDE00\"]", true},
    {"[\"\\\\ud800\"]", true},
    {"[\"\\uD7ff\"]", true},
    {"[\"\\ud800\"]", false},
    {"[\"\\uDC00\"]", false},
    {"[\"\\ude00\\ud83d\"]", false},
    {"[\"\\ud83dx\"]", false},
    {"[\"\\uD83D\\u0041\"]", false},
    {"[\"\\n\\ud83d\\ud83d\"]", false},
    {"\"abc", true},
    {"\"abc\\", true},
    {"", true}
  ]

  test "a body has at most 100 levels, short numbers and whole surrogate pairs" do
    for {body, readable} <- @bodies do
      assert JsonLimits.readable?(body) == readable, String.slice(body, 0, 40)
    end
  end

  test "a body that is not readable is no JSON" do
    deep = String.duplicate("[", 101) <> String.duplicate("]", 101)
    for mode <- [true, false, :signed], do: assert(Http.json(deep, mode) == nil)
  end

  test "a number the decoder refuses stays as its text" do
    long = String.duplicate("9", 10_000)

    assert Http.json("[" <> long <> ",1e400,1.5,-7]") == [
             {:number, long},
             {:number, "1.0e400"},
             1.5,
             -7
           ]
  end
end
