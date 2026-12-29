# frozen_string_literal: true

module BrasilInterface
  # Finds and masks the CPFs and CNPJs of a text (documentScan.R1 to R10).
  module DocumentScan
    # A CPF or CNPJ that `find` found in a text. `start` and `end` count code points, and `end` is right after the last one.
    DocumentMatch = Data.define(:type, :value, :start, :end)

    # A match with its place as byte offsets of the UTF-8 text.
    Found = Data.define(:type, :value, :from, :to)

    MAX_CODE_POINTS = 1_000_000 # documentScan.R1
    # R2 to R4: a CNPJ (group 1) or a CPF, each printed separator optional, with no ASCII letter or digit next to it.
    CANDIDATE = /(?<![0-9A-Za-z])(?:([0-9A-Za-z]{2}\.?[0-9A-Za-z]{3}\.?[0-9A-Za-z]{3}\/?[0-9A-Za-z]{4}-?[0-9]{2})|[0-9]{3}\.?[0-9]{3}\.?[0-9]{3}-?[0-9]{2})(?![0-9A-Za-z])/
    ZEROS = /\A0+\z/
    CNPJ_MASK = "**.***.***/****-**" # R9: no source gives a CNPJ mask, so nothing shows (DEC-403)

    module_function

    # Lists the valid CPFs and CNPJs in a text, in text order. A document written in another form, such as with spaces,
    # is not found, and about 1 in 100 other 11-digit numbers passes as a CPF.
    # Raises invalid_input for a value that is not text or is over 1,000,000 code points.
    def find(text)
      text = checked("documentScan.find", text)
      index = 0
      position = 0
      matches(text).map do |found|
        start = position + text.byteslice(index, found.from - index).to_s.length
        index = found.to
        position = start + (found.to - found.from)
        DocumentMatch.new(type: found.type, value: found.value, start:, end: position)
      end
    end

    # Returns the text with each valid CPF as `***.ddd.ddd-**` and each valid CNPJ as `**.***.***/****-**`. The rest does
    # not change. Raises invalid_input as `find` does.
    def mask(text)
      text = checked("documentScan.mask", text)
      index = 0
      out = +""
      matches(text).each do |found|
        out << text.byteslice(index, found.from - index).to_s
        out << ((found.type == "cpf") ? Cpf.format(found.value, obfuscate: true) : CNPJ_MASK)
        index = found.to
      end
      out << text.byteslice(index..).to_s
    end

    # The text as valid UTF-8 of 1,000,000 code points or fewer, or invalid_input under documentScan.R1.
    def checked(fn, value)
      text = Normalise.text(value)
      raise Error.new(:invalid_input, fn, "documentScan.R1", "#{fn}: value is not text of 1,000,000 code points or fewer") if text.nil? || text.length > MAX_CODE_POINTS

      text
    end

    # The valid CPFs and CNPJs, left to right (R5, R6). A refused candidate moves the search on by one byte, as its first
    # character is ASCII. Byte offsets keep the search linear: code points are counted by the caller, once.
    def matches(text)
      found = [] #: Array[Found]
      at = 0
      while text.byteindex(CANDIDATE, at)
        m = Regexp.last_match #: MatchData
        from, to = m.byteoffset(0) #: [Integer, Integer]
        type, area = m[1].nil? ? ["cpf", Cpf] : ["cnpj", Cnpj]
        value = area.parse(m[0])
        if area.valid?(value) && !ZEROS.match?(value)
          found << Found.new(type:, value:, from:, to:)
          at = to
        else
          at = from + 1
        end
      end
      found
    end

    private_class_method :checked, :matches
    private_constant :CANDIDATE, :ZEROS, :CNPJ_MASK, :MAX_CODE_POINTS, :Found
  end
end
