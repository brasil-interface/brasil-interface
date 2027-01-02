# frozen_string_literal: true

require "net/http"

module BrasilInterface
  module Apis
    # A Net::HTTP that reads at most MAX_HEAD bytes of headers, which Net::HTTP does not limit.
    class LimitedHttp < Net::HTTP
      MAX_HEAD = 262_144 # bytes of the status line, all headers and any interim replies of one reply

      # Counts the bytes read from the socket until the headers end. Net::HTTP closes the connection on the error.
      module HeadLimit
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

      # The headers are read: the body has its own limit.
      def head_read
        @socket.io.head_left = nil
      end

      private

      def on_connect
        super
        @socket.io.extend(HeadLimit).head_left = MAX_HEAD
      end
    end
  end
end
