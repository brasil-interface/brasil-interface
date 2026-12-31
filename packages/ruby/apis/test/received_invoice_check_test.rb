# frozen_string_literal: true

require "test_helper"
require "open3"
require "rbconfig"

# A setting of the whole program, made for another purpose, does not turn off the check of the tax authority's server
# (receivedInvoice.R1). Each setting has a process of its own, received_invoice_program.rb, because the settings are global.
class ReceivedInvoiceCheckTest < Minitest::Test
  %w[mode_constant mode hostname callback version store].each do |setting|
    define_method(:"test_checks_the_server_with_another_#{setting}") do
      paths = $LOAD_PATH.flat_map { |path| ["-I", path.to_s] }
      out, status = Open3.capture2e(RbConfig.ruby, *paths, File.join(__dir__, "received_invoice_program.rb"), setting)

      assert_predicate status, :success?, out
      assert_equal ["good BrasilInterface::ReceivedInvoice::Page 1", "untrusted network 0", "other_host network 0", "old network 0"], out.lines(chomp: true).last(4)
    end
  end
end
