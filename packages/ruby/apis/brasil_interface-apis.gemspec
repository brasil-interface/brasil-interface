# frozen_string_literal: true

Gem::Specification.new do |spec|
  spec.name = "brasil_interface-apis"
  spec.version = "1.1.0"
  spec.summary = "Network clients for Brazilian public data: BCB SGS, IBGE, BrasilAPI and CEP."
  spec.authors = ["Pietro Bondioli"]
  spec.required_ruby_version = ">= 3.2"
  spec.license = "MIT"
  # The eval program of the conformance runner is not part of the library.
  spec.files = (Dir["lib/**/*.rb", "sig/**/*.rbs", base: __dir__] + ["README.md", "LICENSE", "NOTICE"]).grep_v(%r{/(eval|registry(/[^/]+)?)\.rbs?\z})
  spec.homepage = "https://github.com/brasil-interface/brasil-interface"
  spec.metadata = {
    "homepage_uri" => spec.homepage,
    "source_code_uri" => "https://github.com/brasil-interface/brasil-interface/tree/main/packages/ruby/apis",
    "bug_tracker_uri" => "https://github.com/brasil-interface/brasil-interface/issues",
    "rubygems_mfa_required" => "true",
    "allowed_push_host" => "https://rubygems.org"
  }
  spec.require_paths = ["lib"]
  spec.add_dependency "jwt", "~> 3.6"
  spec.add_dependency "rexml", "~> 3.5", ">= 3.5.3"
end
