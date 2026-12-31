# Copyright 2023-2026 Pietro Bondioli
defmodule BrasilInterface.Apis.JsonLimits do
  @moduledoc false
  # The checks of a JSON body before it is parsed: its nesting, its numbers and its escapes (DEC-800, DEC-801).
  # It is a scan and not a regex, because a regex gives up on a very long string.

  @max_depth 100
  @max_number 10_000

  defguardp is_hex(c) when c in ?0..?9 or c in ?a..?f or c in ?A..?F
  defguardp is_high(c) when c in ~c"89abAB"
  defguardp is_low(c) when c in ~c"cdefCDEF"

  @doc "Whether a body may be parsed. It does not say that the body is JSON."
  @spec readable?(String.t()) :: boolean()
  def readable?(text), do: outside(text, 0, 0)

  # Outside a string, with the depth and the characters of the number so far.
  defp outside(_text, depth, number) when depth > @max_depth or number > @max_number, do: false
  defp outside(<<?", rest::binary>>, depth, _number), do: inside(rest, depth)

  defp outside(<<c, rest::binary>>, depth, _number) when c in ~c"[{",
    do: outside(rest, depth + 1, 0)

  defp outside(<<c, rest::binary>>, depth, _number) when c in ~c"]}",
    do: outside(rest, depth - 1, 0)

  defp outside(<<c, rest::binary>>, depth, number) when c in ?0..?9 or c in ~c"-+.eE",
    do: outside(rest, depth, number + 1)

  defp outside(<<_c, rest::binary>>, depth, _number), do: outside(rest, depth, 0)
  defp outside(<<>>, _depth, _number), do: true

  # Inside a string: a surrogate pair is one character, and a surrogate alone is refused.
  defp inside(<<"\\u", d, h, a, b, "\\u", e, l, x, y, rest::binary>>, depth)
       when d in ~c"dD" and is_high(h) and is_hex(a) and is_hex(b) and e in ~c"dD" and is_low(l) and
              is_hex(x) and is_hex(y),
       do: inside(rest, depth)

  defp inside(<<"\\u", d, s, _rest::binary>>, _depth)
       when d in ~c"dD" and (is_high(s) or is_low(s)),
       do: false

  defp inside(<<?\\, _c, rest::binary>>, depth), do: inside(rest, depth)
  defp inside(<<?", rest::binary>>, depth), do: outside(rest, depth, 0)
  defp inside(<<_c, rest::binary>>, depth), do: inside(rest, depth)
  defp inside(<<>>, _depth), do: true
end
