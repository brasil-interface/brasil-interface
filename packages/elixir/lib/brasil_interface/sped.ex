# Copyright 2023-2026 Pietro Bondioli
defmodule BrasilInterface.Sped do
  @moduledoc """
  Offline structural checker for unsigned pipe-delimited SPED EFD-ICMS/IPI text files (sped.R1 to R7).

  Checks line framing, register codes, opening (`0000`) and closing (`9999`) envelope lines,
  `DT_INI <= DT_FIN` dates in `0000`, block closer counts (`x990`), and declared register counts
  in `9900` (including duplicates and missing entries) and `9999`.
  """

  alias BrasilInterface.Error

  defmodule Issue do
    @moduledoc "One structural issue found in a SPED EFD file."
    @enforce_keys [:line, :register, :code, :message]
    defstruct @enforce_keys

    @type t :: %__MODULE__{
            line: non_neg_integer(),
            register: String.t(),
            code: String.t(),
            message: String.t()
          }
  end

  defmodule CheckResult do
    @moduledoc "Result of `BrasilInterface.Sped.check_structure/1`."
    @enforce_keys [:valid, :line_count, :issues]
    defstruct @enforce_keys

    @type t :: %__MODULE__{
            valid: boolean(),
            line_count: pos_integer(),
            issues: [Issue.t()]
          }
  end

  @fn_id "sped.checkStructure"
  @register_re ~r/\A[0-9A-Z]{4}\z/
  @digits_re ~r/\A[0-9]+\z/
  @date8_re ~r/\A([0-9]{2})([0-9]{2})([0-9]{4})\z/

  @doc """
  Checks the envelope structure and line/register counts of a pipe-delimited SPED EFD file.

  Returns `{:error, %Error{kind: :invalid_input}}` for a value that is not a non-empty,
  non-whitespace UTF-8 string (sped.R1).
  """
  @spec check_structure(term()) :: {:ok, CheckResult.t()} | {:error, Error.t()}
  def check_structure(value) do
    if is_binary(value) and String.valid?(value) and String.trim(value) != "" do
      {:ok, run_checks(value)}
    else
      {:error,
       Error.new(:invalid_input, @fn_id, "SPED content must be a non-empty string", "sped.R1")}
    end
  end

  @doc "Like `check_structure/1`, raising on error."
  @spec check_structure!(term()) :: CheckResult.t()
  def check_structure!(value) do
    value
    |> check_structure()
    |> Error.unwrap!()
  end

  defp run_checks(value) do
    lines = split_lines(value)
    line_count = length(lines)
    {parsed, counts, block_counts, line_issues} = parse_lines(lines)
    envelope_issues = check_envelope(parsed, line_count)
    row_issues = check_rows(parsed, counts, block_counts, line_count)
    issues = line_issues ++ envelope_issues ++ row_issues
    %CheckResult{valid: issues == [], line_count: line_count, issues: issues}
  end

  defp split_lines(value) do
    normalized = String.replace(value, "\r\n", "\n")

    trimmed =
      if String.ends_with?(normalized, "\n"),
        do: binary_part(normalized, 0, byte_size(normalized) - 1),
        else: normalized

    String.split(trimmed, "\n")
  end

  defp parse_lines(lines) do
    {parsed_rev, counts, block_counts, issues_rev} =
      lines
      |> Enum.with_index(1)
      |> Enum.reduce({[], %{}, %{}, []}, &parse_line/2)

    {Enum.reverse(parsed_rev), counts, block_counts, Enum.reverse(issues_rev)}
  end

  defp parse_line({raw, line_no}, {parsed, counts, block_counts, issues}) do
    if bad_framing?(raw) do
      issue = issue(line_no, "", "bad_framing", "line must start and end with '|'")
      {parsed, counts, block_counts, [issue | issues]}
    else
      fields =
        raw
        |> binary_part(1, byte_size(raw) - 2)
        |> String.split("|")

      reg = List.first(fields, "")
      accept_line(line_no, reg, fields, {parsed, counts, block_counts, issues})
    end
  end

  defp bad_framing?(raw) do
    byte_size(raw) < 2 or not String.starts_with?(raw, "|") or not String.ends_with?(raw, "|")
  end

  defp accept_line(line_no, reg, fields, {parsed, counts, block_counts, issues}) do
    if Regex.match?(@register_re, reg) do
      next_counts = Map.update(counts, reg, 1, &(&1 + 1))
      blk = binary_part(reg, 0, 1)
      next_blocks = Map.update(block_counts, blk, 1, &(&1 + 1))
      {[{line_no, reg, fields} | parsed], next_counts, next_blocks, issues}
    else
      issue = issue(line_no, reg, "bad_register", "invalid register code: #{reg}")
      {parsed, counts, block_counts, [issue | issues]}
    end
  end

  defp check_envelope(parsed, line_count) do
    opening = check_opening(List.first(parsed))
    closing = check_closing(List.last(parsed), line_count)
    opening ++ closing
  end

  defp check_opening({1, "0000", _fields}), do: []
  defp check_opening({_line_no, reg, _fields}), do: [opening_issue(reg)]
  defp check_opening(nil), do: [opening_issue("")]

  defp opening_issue(reg),
    do: issue(1, reg, "missing_opening", "first line must be register 0000")

  defp check_closing({line_count, "9999", _fields}, line_count), do: []
  defp check_closing({_line_no, reg, _fields}, line_count), do: [closing_issue(line_count, reg)]
  defp check_closing(nil, line_count), do: [closing_issue(line_count, "")]

  defp closing_issue(line_count, reg),
    do: issue(line_count, reg, "missing_closing", "last line must be register 9999")

  defp check_rows(parsed, counts, block_counts, line_count) do
    {row_issues, seen_9900} =
      Enum.reduce(parsed, {[], MapSet.new()}, fn row, {acc, seen} ->
        {issues, next_seen} = check_row(row, counts, block_counts, line_count, seen)
        {acc ++ issues, next_seen}
      end)

    row_issues ++ check_missing_9900(counts, seen_9900)
  end

  defp check_missing_9900(counts, seen_9900) do
    if Map.get(counts, "9900", 0) > 0 do
      counts
      |> Map.keys()
      |> Enum.sort()
      |> Enum.reject(&MapSet.member?(seen_9900, &1))
      |> Enum.map(
        &issue(0, &1, "missing_register_count", "missing 9900 count for register #{&1}")
      )
    else
      []
    end
  end

  defp check_row({line_no, "0000", fields}, _counts, _block_counts, _line_count, seen) do
    dt_ini_raw = Enum.at(fields, 3, "")
    dt_fin_raw = Enum.at(fields, 4, "")
    {check_date_range(line_no, dt_ini_raw, dt_fin_raw), seen}
  end

  defp check_row({line_no, "9900", fields}, counts, _block_counts, _line_count, seen) do
    target = Enum.at(fields, 1, "")
    declared_raw = Enum.at(fields, 2, "")
    {dup_issues, next_seen} = track_9900(line_no, target, seen)
    actual = Map.get(counts, target, 0)

    count_issues =
      check_count(
        declared_raw,
        actual,
        line_no,
        "9900",
        "register_count_mismatch",
        "register #{target} count mismatch: declared #{declared_raw}, actual #{actual}"
      )

    {dup_issues ++ count_issues, next_seen}
  end

  defp check_row({line_no, reg, fields}, _counts, block_counts, _line_count, seen)
       when binary_part(reg, 1, 3) == "990" do
    blk = binary_part(reg, 0, 1)
    actual = Map.get(block_counts, blk, 0)
    declared_raw = Enum.at(fields, 1, "")
    code = if reg == "9990", do: "block9_count_mismatch", else: "block_count_mismatch"

    issues =
      check_count(
        declared_raw,
        actual,
        line_no,
        reg,
        code,
        "block #{blk} count mismatch: declared #{declared_raw}, actual #{actual}"
      )

    {issues, seen}
  end

  defp check_row({line_no, "9999", fields}, _counts, _block_counts, line_count, seen) do
    declared_raw = Enum.at(fields, 1, "")

    issues =
      check_count(
        declared_raw,
        line_count,
        line_no,
        "9999",
        "line_count_mismatch",
        "line count mismatch: declared #{declared_raw}, actual #{line_count}"
      )

    {issues, seen}
  end

  defp check_row(_row, _counts, _block_counts, _line_count, seen), do: {[], seen}

  defp track_9900(line_no, target, seen) do
    if MapSet.member?(seen, target) do
      {[
         issue(
           line_no,
           "9900",
           "duplicate_register_count",
           "duplicate 9900 count for register #{target}"
         )
       ], seen}
    else
      {[], MapSet.put(seen, target)}
    end
  end

  defp check_date_range(line_no, dt_ini_raw, dt_fin_raw) do
    if Regex.match?(@date8_re, dt_ini_raw) and Regex.match?(@date8_re, dt_fin_raw) do
      compare_dates(line_no, parse_ddmmyyyy(dt_ini_raw), parse_ddmmyyyy(dt_fin_raw))
    else
      []
    end
  end

  defp compare_dates(line_no, ini, fin) when is_nil(ini) or is_nil(fin) do
    [issue(line_no, "0000", "invalid_date_range", "invalid DT_INI or DT_FIN date")]
  end

  defp compare_dates(line_no, ini, fin) do
    if Date.compare(ini, fin) == :gt do
      [issue(line_no, "0000", "invalid_date_range", "DT_INI is after DT_FIN")]
    else
      []
    end
  end

  defp parse_ddmmyyyy(raw) do
    [_full, day_s, month_s, year_s] = Regex.run(@date8_re, raw)
    day = String.to_integer(day_s)
    month = String.to_integer(month_s)
    year = String.to_integer(year_s)

    with true <- year >= 1,
         {:ok, date} <- Date.new(year, month, day) do
      date
    else
      _other -> nil
    end
  end

  defp check_count(declared_raw, actual, line_no, reg, code, message) do
    declared =
      if Regex.match?(@digits_re, declared_raw), do: String.to_integer(declared_raw), else: -1

    if declared == actual, do: [], else: [issue(line_no, reg, code, message)]
  end

  defp issue(line, register, code, message) do
    %Issue{line: line, register: register, code: code, message: message}
  end
end
