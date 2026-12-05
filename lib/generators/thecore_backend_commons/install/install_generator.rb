require "rails/generators"

module ThecoreBackendCommons
  module Generators
    # `bin/rails generate thecore_backend_commons:install`: writes the host's config/cable.yml, Solid
    # Cable in the app's own database in production (#11, thecore ADR 0017 stage 2). The host owns
    # the file, and this is the only content it should have, so a Redis one is replaced.
    class InstallGenerator < Rails::Generators::Base
      source_root File.expand_path("templates", __dir__)
      desc "Writes config/cable.yml: Solid Cable in the app's database in production, async in " \
           "development, test in test."

      def create_cable_yml
        copy_file "cable.yml", "config/cable.yml", force: true
      end
    end
  end
end
