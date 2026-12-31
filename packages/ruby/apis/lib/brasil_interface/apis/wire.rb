# frozen_string_literal: true

module BrasilInterface
  module Apis
    # Builds a record argument from a JSON object for the apis eval registry (C-OPT-1, C-NAME-5).
    module Wire
      # The int64 range that a whole number is saturated to (DEC-336).
      INT64 = (-(2**63))..(2**63 - 1) #: Range[Integer]

      module_function

      def record(fn, klass, json)
        fields = klass.members.to_h { |member| [camel(member), member] }
        return json unless json.is_a?(Hash)

        unknown = json.keys - fields.keys
        raise ApiError.bad_argument(fn, unknown.first, "C-OPT-1", "unknown field #{unknown.first}") unless unknown.empty?

        values = fields.to_h { |name, member| [member, whole(json[name])] } #: Hash[Symbol, untyped]
        klass.new(**values)
      end

      # A whole Float (2.0, 1e20) as an Integer, any other value as it is (DEC-336).
      def whole(value)
        (value.is_a?(Float) && value.finite? && value.truncate == value) ? value.clamp(INT64.begin, INT64.end).to_i : value
      end

      def camel(name)
        head, *rest = name.to_s.split("_")
        [head, *rest.map(&:capitalize)].join
      end
    end
  end
end
