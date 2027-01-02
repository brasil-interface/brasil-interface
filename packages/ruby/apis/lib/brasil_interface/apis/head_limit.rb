# frozen_string_literal: true

module BrasilInterface
  module Apis
    # Limits the lines of a reply that are not its body, which Net::HTTP does not: the headers, and the chunk-size and
    # trailer lines of a chunked body. A socket with this module reads MAX_HEAD bytes, and as many again after each
    # `refill`. Net::HTTP closes the connection on the error.
    module HeadLimit
      # Bytes of the status line, all headers and any interim replies of one reply, or between two pieces of its body.
      MAX_HEAD = 262_144

      # The socket of a started Net::HTTP, now with the limit, or nil when it has none: a test stub may not connect.
      def self.on(http)
        socket = http.instance_variable_get(:@socket)
        return nil if socket.nil?

        socket.io.extend(self).tap(&:refill)
      end

      def refill
        @left = MAX_HEAD
      end

      def read_nonblock(size, *, **)
        left = @left
        raise IOError, "the lines around the body are over 256 KiB" if left.zero?

        read = super([size, left].min, *, **)
        @left = left - read.bytesize if read.is_a?(String)
        read
      end
    end
  end
end
