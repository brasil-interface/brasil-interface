# frozen_string_literal: true

require "date"

module BrasilInterface
  # Offline pre-submission structural checker for unsigned pipe-delimited SPED EFD-ICMS/IPI files (sped.R1 to R7).
  module Sped
    # One structural issue found in an unsigned SPED EFD-ICMS/IPI file.
    SpedIssue = Data.define(:line, :register, :code, :message)

    # Result of `check_structure`.
    SpedCheckResult = Data.define(:valid, :line_count, :issues)

    # One parsed, framed SPED line with a valid 4-character register code.
    ParsedLine = Data.define(:line_no, :register, :fields)

    REG_RE = /\A[0-9A-Z]{4}\z/
    DIGITS_RE = /\A[0-9]+\z/
    DATE8_RE = /\A([0-9]{2})([0-9]{2})([0-9]{4})\z/

    module_function

    # Checks the envelope structure, block closers (`x990`), register counts (`9900`), and opening dates (`0000`)
    # of an unsigned pipe-delimited SPED EFD-ICMS/IPI file.
    # Raises `invalid_input` (sped.R1) when `value` is not a non-empty, non-whitespace-only UTF-8 string.
    def check_structure(value)
      fn = "sped.checkStructure"
      text = Normalise.text(value)
      if text.nil? || Normalise.trim(text) == ""
        raise Error.new(:invalid_input, fn, "sped.R1", "#{fn}: SPED content must be a non-empty string")
      end

      lines = split_lines(text)
      line_count = lines.length
      issues = [] #: Array[SpedIssue]
      counts = Hash.new(0) #: Hash[String, Integer]
      block_counts = Hash.new(0) #: Hash[String, Integer]
      parsed = [] #: Array[ParsedLine]
      parse_lines(lines, issues, counts, block_counts, parsed)

      check_envelope(parsed, line_count, issues)
      check_registers(parsed, counts, block_counts, line_count, issues)

      SpedCheckResult.new(valid: issues.empty?, line_count:, issues:)
    end

    def split_lines(text)
      normalized = text.gsub("\r\n", "\n")
      body = normalized.end_with?("\n") ? normalized.delete_suffix("\n") : normalized
      body.split("\n", -1)
    end

    def parse_lines(lines, issues, counts, block_counts, parsed)
      lines.each_with_index do |raw, idx|
        line_no = idx + 1
        if !raw.start_with?("|") || !raw.end_with?("|") || raw.length < 2
          issues << SpedIssue.new(line: line_no, register: "", code: "bad_framing", message: "line must start and end with '|'")
          next
        end
        fields = raw[1, raw.length - 2].to_s.split("|", -1)
        reg = fields.fetch(0, "")
        unless REG_RE.match?(reg)
          issues << SpedIssue.new(line: line_no, register: reg, code: "bad_register", message: "invalid register code: #{reg}")
          next
        end
        counts[reg] += 1
        block_counts[reg[0].to_s] += 1
        parsed << ParsedLine.new(line_no:, register: reg, fields:)
      end
    end

    def check_envelope(parsed, line_count, issues)
      first = parsed.first
      if first.nil? || first.line_no != 1 || first.register != "0000"
        issues << SpedIssue.new(line: 1, register: first ? first.register : "", code: "missing_opening", message: "first line must be register 0000")
      end
      last = parsed.last
      if last.nil? || last.line_no != line_count || last.register != "9999"
        issues << SpedIssue.new(line: line_count, register: last ? last.register : "", code: "missing_closing", message: "last line must be register 9999")
      end
    end

    def check_registers(parsed, counts, block_counts, line_count, issues)
      seen_9900 = {} #: Hash[String, bool]
      parsed.each do |row|
        reg = row.register
        if reg == "0000"
          check_opening_dates(row, issues)
        elsif reg == "9900"
          check_register_count(row, counts, seen_9900, issues)
        elsif reg.end_with?("990")
          blk = reg[0].to_s
          code = (reg == "9990") ? "block9_count_mismatch" : "block_count_mismatch"
          check_declared_count(row, 1, block_counts[blk], code, "block #{blk} count mismatch", issues)
        elsif reg == "9999"
          check_declared_count(row, 1, line_count, "line_count_mismatch", "line count mismatch", issues)
        end
      end
      check_missing_register_counts(counts, seen_9900, issues) if counts["9900"] > 0
    end

    def check_register_count(row, counts, seen_9900, issues)
      target = row.fields.fetch(1, "")
      if seen_9900.key?(target)
        issues << SpedIssue.new(line: row.line_no, register: "9900", code: "duplicate_register_count", message: "duplicate 9900 count for register #{target}")
      else
        seen_9900[target] = true
      end
      check_declared_count(row, 2, counts[target], "register_count_mismatch", "register #{target} count mismatch", issues)
    end

    def check_missing_register_counts(counts, seen_9900, issues)
      counts.keys.sort.each do |reg|
        next if seen_9900.key?(reg)

        issues << SpedIssue.new(line: 0, register: reg, code: "missing_register_count", message: "missing 9900 count for register #{reg}")
      end
    end

    def check_declared_count(row, index, actual, code, label, issues)
      declared_raw = row.fields.fetch(index, "")
      declared = DIGITS_RE.match?(declared_raw) ? declared_raw.to_i : -1
      return if declared == actual

      issues << SpedIssue.new(line: row.line_no, register: row.register, code:, message: "#{label}: declared #{declared_raw}, actual #{actual}")
    end

    def check_opening_dates(row, issues)
      ini_match = DATE8_RE.match(row.fields.fetch(3, ""))
      fin_match = DATE8_RE.match(row.fields.fetch(4, ""))
      return if ini_match.nil? || fin_match.nil?

      ini = date_key(ini_match)
      fin = date_key(fin_match)
      if ini.nil? || fin.nil?
        issues << SpedIssue.new(line: row.line_no, register: "0000", code: "invalid_date_range", message: "invalid DT_INI or DT_FIN date")
      elsif ini > fin
        issues << SpedIssue.new(line: row.line_no, register: "0000", code: "invalid_date_range", message: "DT_INI is after DT_FIN")
      end
    end

    def date_key(match)
      day = match[1].to_i
      month = match[2].to_i
      year = match[3].to_i
      return nil if year < 1 || !Date.valid_date?(year, month, day, Date::GREGORIAN)

      (year * 10_000) + (month * 100) + day
    end

    private_class_method :split_lines, :parse_lines, :check_envelope, :check_registers,
      :check_register_count, :check_missing_register_counts, :check_declared_count,
      :check_opening_dates, :date_key
    private_constant :REG_RE, :DIGITS_RE, :DATE8_RE, :ParsedLine
  end
end
