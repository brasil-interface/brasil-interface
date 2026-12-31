# frozen_string_literal: true

require "rexml/parsers/baseparser"
require "rexml/source"
require "rexml/text"

module BrasilInterface
  module Apis
    # XML read with REXML, the parser that comes with Ruby. It takes no DOCTYPE (receivedInvoice.R5).
    module Xml
      # `text` is the text and CDATA directly in it, without comments. The names of `attributes` have their prefix.
      Element = Struct.new(:namespace, :name, :attributes, :children, :text)

      # Text that is UTF-8 whatever encoding it declares: REXML would convert it.
      class Utf8Source < REXML::Source
        def encoding=(_declared)
        end
      end

      # Over one of these a text could take minutes, so it is not read. A document has its own limit of `<` (receivedInvoice.R5).
      MAX_TAGS = 1000
      MAX_NAMESPACES = 1000
      MAX_QUOTES = 2000
      MAX_DEPTH = 100
      # A namespace over 256 characters as it is written, whether it is used or not. REXML hashes it for each attribute with its
      # prefix. The name has no space, so the time grows with the text alone.
      LONG_NAMESPACE = /\sxmlns(?::[^\s=]*+)?\s*+=\s*+(?:"[^"]{257}|'[^']{257})/
      NONE = Array.new(0).freeze
      XML_NAMESPACE = "http://www.w3.org/XML/1998/namespace"
      # A `&` that begins none of the references XML has without a DOCTYPE. REXML leaves it in the text.
      BAD_REFERENCE = /&(?!(?:amp|lt|gt|quot|apos|#[0-9]+|#x[0-9A-Fa-f]+);)/

      module_function

      # The root, or nil for text that is not well-formed, has a DOCTYPE or is over a limit. REXML skips one byte order mark.
      def root_of(text, max_tags = MAX_TAGS)
        return nil if hostile?(text, max_tags)

        # Line breaks are read as LF before the rest (XML 1.0, 2.11). REXML also changes the encoding of the text it gets.
        parser = REXML::Parsers::BaseParser.new(Utf8Source.new(text.gsub("\r\n", "\n").tr("\r", "\n")))
        top = Element.new(children: NONE, text: "")
        read(parser, top)
        # REXML takes a second root when it is empty.
        top.children.first if top.children.one?
      rescue
        # A document REXML cannot read must not stop the others, whatever the error (receivedInvoice.R8).
        nil
      end

      # Whether a text is over a limit. The split stops at the limit, as the text may have 16 MiB (receivedInvoice.R5).
      def hostile?(text, max_tags)
        text.count("<") > max_tags || text.split("xmlns", MAX_NAMESPACES + 2).length > MAX_NAMESPACES + 1 ||
          text.each_line("<").any? { |piece| piece.count(%("')) > MAX_QUOTES } ||
          text.match?(LONG_NAMESPACE)
      end

      # Adds the elements of a document to `top`. The uris of each prefix are a stack, so the time does not grow with the depth.
      def read(parser, top)
        open = [[top, NONE]] #: Array[[Element, Array[String]]]
        uris = Hash.new { |all, prefix| all[prefix] = [] } #: Hash[String, Array[String?]]
        uris[""] << nil
        uris["xml"] << XML_NAMESPACE
        loop do
          event, value, attributes = parser.pull
          case event
          when :start_element
            # `open` has the top too.
            raise ArgumentError, "too deep" if open.length > MAX_DEPTH

            element, declared = started(value, attributes, uris)
            parent = open.last.first
            parent.children = [] if parent.children.empty?
            parent.children << element
            open << [element, declared]
          when :end_element
            open.last.last.each { |prefix| uris[prefix].pop }
            open.pop
          when :text then add(open.last.first, decoded(value))
          when :cdata then add(open.last.first, value)
          # It comes before REXML reads what the DOCTYPE declares.
          when :start_doctype then raise ArgumentError, "a DOCTYPE"
          when :end_document then break
          end
        end
      end

      def add(element, text)
        element.text = +"" if element.text.empty?
        element.text << text
      end

      # An element, and the prefixes it declares. The empty values are shared: there may be 150,000 elements.
      def started(tag, raw, uris)
        attributes = raw.transform_values { |value| decoded(value.tr("\t\n", " ")) }
        declared = attributes.filter_map do |name, uri|
          next unless name == "xmlns" || name.start_with?("xmlns:")

          prefix = name.delete_prefix("xmlns").delete_prefix(":")
          uris[prefix] << uri
          prefix
        end
        prefix, _, name = tag.rpartition(":")
        [Element.new(uris[prefix].last, name, attributes, NONE, ""), declared]
      end

      # Raw text with its references read, once each.
      def decoded(raw)
        return raw unless raw.include?("&")
        raise ArgumentError, "a bad reference" if BAD_REFERENCE.match?(raw)

        # The limit of REXML is for entities of a DOCTYPE, and here no reference grows.
        REXML::Text.unnormalize(raw, entity_expansion_text_limit: raw.bytesize)
      end

      # The child elements with this namespace and name, none without a parent.
      def children_of(parent, namespace, name)
        parent&.children.to_a.select { |child| child.name == name && child.namespace == namespace }
      end

      # The element at a path of names, or nil when a step is absent or comes twice.
      def element_at(start, namespace, *path)
        path.reduce(start) do |parent, name|
          found = children_of(parent, namespace, name)
          found.first if found.one?
        end
      end

      # The text of an element, or nil when it has a child element.
      def text_of(element)
        element.text if element.children.empty?
      end
    end
  end
end
