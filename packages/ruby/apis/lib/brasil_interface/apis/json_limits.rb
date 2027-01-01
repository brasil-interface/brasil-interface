# frozen_string_literal: true

module BrasilInterface
  module Apis
    # The checks of a JSON body before it is parsed: its nesting, its numbers and its escapes (DEC-800, DEC-801).
    module JsonLimits
      module_function

      MAX_DEPTH = 100
      STRING = /"[^"\\]*+(?:\\.[^"\\]*+)*+"?/mn
      # It looks only where a number starts, so that its time grows with the body alone.
      LONG_NUMBER = /(?<![-+.0-9eE])[-+.0-9eE]{10001}/n
      SURROGATE = /\\u[dD][89a-fA-F]/n
      # An escape: a surrogate pair, a surrogate alone (group 1), or any other.
      ESCAPE = /\\(?:u[dD][89abAB][0-9a-fA-F]{2}\\u[dD][c-fC-F][0-9a-fA-F]{2}|(u[dD][89a-fA-F])|.)/mn

      # Whether a body may be parsed. It does not say that the body is JSON.
      def readable?(body)
        bytes = body.b
        return false if SURROGATE.match?(bytes) && lone_surrogate?(bytes)

        bare = bytes.gsub(STRING, " ")
        !LONG_NUMBER.match?(bare) && shallow?(bare.delete("^[]{}"))
      end

      def lone_surrogate?(bytes)
        bytes.scan(ESCAPE) { return true if $1 }
        false
      end

      def shallow?(brackets)
        depth = 0
        brackets.each_byte do |byte|
          depth += (byte == 0x5b || byte == 0x7b) ? 1 : -1
          return false if depth > MAX_DEPTH
        end
        true
      end
    end
  end
end
