# frozen_string_literal: true

require "test_helper"

# What each gem would ship, and the only host `gem push` may send it to (docs/ci-security.md).
class GemspecTest < Minitest::Test
  ROOT = File.expand_path("..", __dir__)
  SPECS = %w[brasil_interface.gemspec apis/brasil_interface-apis.gemspec].map { |path| Gem::Specification.load(File.join(ROOT, path)) }

  def test_a_push_can_only_go_to_rubygems
    SPECS.each { |spec| assert_equal "https://rubygems.org", spec.metadata.fetch("allowed_push_host") }
  end

  def test_the_eval_program_is_not_shipped
    SPECS.each do |spec|
      assert_includes spec.files.join(" "), ".rb"
      assert_empty spec.files.grep(/eval|registry/)
    end
  end
end
