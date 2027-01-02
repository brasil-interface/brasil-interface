# frozen_string_literal: true

require "json"

module BrasilInterface
  # Internal to the Pix areas, not public (pixBody.ts): reads the JSON body of a Pix API notification. Every wrong shape
  # is invalid_input.
  module PixBody
    AMOUNT = /\A[0-9]{1,10}\.[0-9]{2}\z/
    # A string of JSON, with its escapes. Taking it out leaves every `/` that is outside a string.
    STRING = /"(?:[^"\\]++|\\.)*+"/m
    MAX_DEPTH = 64 # levels of objects and arrays; counted here, as versions of the json gem count them differently
    MAX_CODE_POINTS = 1_000_000 # the cap of a body, counted on the raw text before the parse

    # Reads the body of one function. `rule` is the rule of a wrong shape that names no other rule.
    class Reader
      def initialize(fn, rule)
        @fn = fn
        @rule = rule
      end

      # Raises invalid_input for `what`, under `rule`.
      def bad!(what, rule = @rule)
        raise Error.new(:invalid_input, @fn, "#{@fn.split(".").first}.#{rule}", "#{@fn}: bad #{what}")
      end

      # The object of the body. A body that is not JSON, or is JSON but not an object, is invalid_input.
      def parse(body)
        object(read_json(body), "body")
      end

      # The object `value` of the field `what`.
      def object(value, what)
        bad!(what) unless value.is_a?(Hash)

        value
      end

      # An object inside `node`, empty when it is absent.
      def child(node, name)
        value = node[name]
        value.nil? ? {} : object(value, name)
      end

      # The objects of a list, or nil when the list is absent. A value that is not a list breaks `rule`.
      def list(node, name, rule = @rule)
        value = node[name]
        return nil if value.nil?

        bad!(name, rule) unless value.is_a?(Array)

        value.map { |item| object(item, name) }
      end

      # The text of a field, which is not empty, or nil when the field is absent.
      def optional(node, name)
        value = node[name]
        return nil if value.nil?

        text = Normalise.text(value)
        bad!(name) if text.nil? || text.empty?

        text
      end

      # The text of a field that is there.
      def text(node, name)
        optional(node, name) || bad!(name)
      end

      # An amount in reais, as it comes, or nil when the field is absent.
      def optional_amount(node, name)
        value = optional(node, name)
        bad!(name) if value && !AMOUNT.match?(value)

        value
      end

      # An amount in reais, as it comes, of a field that is there.
      def amount(node, name)
        optional_amount(node, name) || bad!(name)
      end

      private

      # The JSON value of the text. A `/` outside a string is a comment, which some versions of the json gem accept, and
      # RFC 8259 does not. Every failure of the reader is invalid_input.
      def read_json(body)
        text = Normalise.text(body)
        bad!("body") if text.nil? || text.length > MAX_CODE_POINTS

        bare = text.gsub(STRING, '""')
        bad!("body") if bare.include?("/") || !shallow?(bare.delete("^[]{}"))

        begin
          JSON.parse(text, max_nesting: false)
        rescue StandardError, SystemStackError
          bad!("body")
        end
      end

      def shallow?(brackets)
        depth = 0
        brackets.each_char { |char| return false if (depth += "[{".include?(char) ? 1 : -1) > MAX_DEPTH }
        true
      end
    end

    private_constant :AMOUNT, :STRING, :MAX_DEPTH, :MAX_CODE_POINTS
  end
end
