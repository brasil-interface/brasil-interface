# frozen_string_literal: true

module BrasilInterface
  module Apis
    # Limits the headers of a reply, which Net::HTTP does not: a socket with this module counts the bytes read
    # until `head_left` is nil. Net::HTTP closes the connection on the error.
    module HeadLimit
      MAX_HEAD = 262_144 # bytes of the status line, all headers and any interim replies of one reply

      # The socket of a started Net::HTTP, now with the limit, or nil when it has none: a test stub may not connect.
      def self.on(http)
        socket = http.instance_variable_get(:@socket)
        return nil if socket.nil?

        socket.io.extend(self).tap { |io| io.head_left = MAX_HEAD }
      end

      attr_writer :head_left

      def read_nonblock(size, *, **)
        left = @head_left
        return super if left.nil?
        raise IOError, "the reply headers are over 256 KiB" if left.zero?

        read = super([size, left].min, *, **)
        @head_left = left - read.bytesize if read.is_a?(String)
        read
      end
    end
  end
end
