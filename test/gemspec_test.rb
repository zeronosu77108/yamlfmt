# frozen_string_literal: true

require "test_helper"

class GemspecTest < Minitest::Test
  def test_requires_a_psych_version_with_safe_load_stream
    gemspec = load_gemspec
    requirement = gemspec.runtime_dependencies.find { |dependency| dependency.name == "psych" }.requirement

    refute requirement.satisfied_by?(Gem::Version.new("5.2.4"))
    assert requirement.satisfied_by?(Gem::Version.new("5.2.5"))
  end

  def test_packages_only_runtime_and_documentation_files
    files = load_gemspec.files

    assert_includes files, "LICENSE"
    assert_includes files, "README.md"
    assert_includes files, "exe/yamlfmt"
    assert_includes files, "lib/yamlfmt.rb"
    refute_includes files, "Rakefile"
    refute_includes files, ".ruby-version"
    refute_includes files, ".standard.yml"
    assert_empty(files.grep(%r{\A(test|bin|\.github)/}))
  end

  private

  def load_gemspec
    Gem::Specification.load(File.expand_path("../yamlfmt.gemspec", __dir__))
  end
end
