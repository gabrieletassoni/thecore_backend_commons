require "minitest/autorun"
require "rubygems"

# What the published gem declares, read from the gemspec as `gem build` does (no Rails boot).
class GemspecTest < Minitest::Test
  SPEC = Dir.chdir(File.expand_path("..", __dir__)) { Gem::Specification.load("thecore_backend_commons.gemspec") }

  # The ATOM CI line's Rails line (thecore ADR 0012) and the MIT licence every thecore_* ATOM
  # declares (thecore ADR 0015, thecore_backend_commons#8).
  def test_rails_8_1_only_and_the_mit_licence_with_its_file
    rails = SPEC.runtime_dependencies.find { |d| d.name == "rails" }
    assert rails, "rails is a runtime dependency"
    assert rails.requirement.satisfied_by?(Gem::Version.new("8.1.0"))
    refute rails.requirement.satisfied_by?(Gem::Version.new("8.0.4"))
    refute rails.requirement.satisfied_by?(Gem::Version.new("8.2.0"))
    assert_equal ["MIT"], SPEC.licenses
    assert_includes SPEC.files, "LICENSE"
  end

  # Floors of the two ATOMs whose behaviour this gem relies on (#13): thecore_auth_commons 3.14 seeds
  # blank settings rows (AUTH-014, which BC-054 assumes) and thecore_settings 3.7 brings the secret
  # settings. Every release/3 host already locks both.
  def test_floors_of_thecore_auth_commons_and_thecore_settings
    auth = SPEC.runtime_dependencies.find { |d| d.name == "thecore_auth_commons" }
    settings = SPEC.runtime_dependencies.find { |d| d.name == "thecore_settings" }
    refute auth.requirement.satisfied_by?(Gem::Version.new("3.13.9"))
    assert auth.requirement.satisfied_by?(Gem::Version.new("3.14.0"))
    refute auth.requirement.satisfied_by?(Gem::Version.new("4.0.0"))
    refute settings.requirement.satisfied_by?(Gem::Version.new("3.6.9"))
    assert settings.requirement.satisfied_by?(Gem::Version.new("3.7.0"))
    refute settings.requirement.satisfied_by?(Gem::Version.new("4.0.0"))
  end

  # .xls was dropped (thecore_backend_commons#9, maintainer decision 2026-12-07): roo-xls brought
  # `spreadsheet`, GPL-3.0, which the licence gate refuses. Spreadsheets are read with roo alone.
  def test_reads_spreadsheets_with_roo_and_never_with_roo_xls
    names = SPEC.runtime_dependencies.map(&:name)
    assert_includes names, "roo"
    refute_includes names, "roo-xls"
    refute_includes names, "spreadsheet"
  end
end
