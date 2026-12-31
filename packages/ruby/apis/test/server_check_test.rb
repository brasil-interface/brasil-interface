# frozen_string_literal: true

require "test_helper"
require "open3"
require "rbconfig"

# A setting of the whole program, made for another purpose, does not turn off the check of the server when a request has
# a secret (govbr.R5). Each case is a process of its own, server_check_program.rb, because the settings are global.
class ServerCheckTest < Minitest::Test
  # What the program prints: the outcome of the request with a secret and the requests that came to the server, then the
  # same for a request without a secret.
  def outcome(setting, certificate)
    paths = $LOAD_PATH.flat_map { |path| ["-I", path.to_s] }
    out, status = Open3.capture2e(RbConfig.ruby, *paths, File.join(__dir__, "server_check_program.rb"), setting, certificate)

    assert_predicate status, :success?, out
    out.lines.last.to_s.split
  end

  def test_no_setting_of_the_program_lets_a_bad_certificate_pass
    [%w[mode untrusted], %w[mode other_host], %w[hostname other_host], %w[callback untrusted], %w[callback other_host]].each do |setting, certificate|
      # The same server takes a request of a client that uses the setting, except that a callback says nothing of the host.
      other = (setting == "callback" && certificate == "other_host") ? %w[network 0] : %w[200 1]

      assert_equal ["network", "0", *other], outcome(setting, certificate), "#{setting}, #{certificate}"
    end
  end

  def test_an_authority_that_the_program_added_is_trusted
    assert_equal %w[200 1 200 2], outcome("none", "good")
  end
end
