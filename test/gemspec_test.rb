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

  # BC-084: no spreadsheet reader at all since 3.19.0 (#34); roo-xls's `spreadsheet` is GPL-3.0
  # (thecore_backend_commons#9), so neither may come back.
  def test_bc_084_no_spreadsheet_reader_is_a_dependency
    names = SPEC.runtime_dependencies.map(&:name)
    refute_includes names, "roo"
    refute_includes names, "roo-xls"
    refute_includes names, "spreadsheet"
  end

  # BC-079: the libraries every host gets from this gem, and the ones it stopped bringing in 3.19.0
  # (#33): each user declares its own (model_driven_api http_accept_language, zpl_management ulid,
  # ostruct and active_storage_validations, thecore_download_documents csv).
  def test_bc_079_brings_only_what_its_code_uses
    names = SPEC.runtime_dependencies.map(&:name)
    %w[web-push solid_cable deep_merge rails-i18n devise-i18n jwt].each { |name| assert_includes names, name }
    %w[ostruct csv ulid seed_dump http_accept_language active_storage_validations roo].each do |name|
      refute_includes names, name
    end
  end
end
