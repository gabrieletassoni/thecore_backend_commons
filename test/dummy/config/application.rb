require_relative "boot"

require "rails/all"

# Stub missing framework config accessors before engines load their initializers.
# thecore_background_jobs references config.action_mailbox and config.action_mailer
# at initializer time; these stubs make those calls no-ops so the dummy app boots
# without the full action_mailbox/action_mailer stack.
stub_class = Class.new do
  def method_missing(name, *args, &block)
    name_s = name.to_s
    return false if name_s.end_with?("?")
    return nil   if name_s.end_with?("=") || args.any? || block
    ivar = :"@_s_#{name_s.gsub(/\W/, "_")}"
    instance_variable_get(ivar) || instance_variable_set(ivar, self.class.new)
  end
  # Do NOT implement to_ary — prevents implicit Array coercion that breaks
  # ActionMailer railtie's @paths.concat(config.action_mailer.mailers_paths).
  def respond_to_missing?(name, *) = name.to_s != "to_ary"
end

Rails::Application::Configuration.prepend(Module.new do
  # Stub action_mailbox (not in rails/all) and assets: the host's asset pipeline (host contract,
  # docs/BEHAVIOUR_INVENTORY.md), which Mission Control - Jobs (through thecore_background_jobs)
  # configures unguarded at boot. This gem's own asset prefix is guarded and needs no stub.
  %i[action_mailbox assets].each do |fw|
    define_method(fw) { instance_variable_get(:"@_stub_#{fw}") || instance_variable_set(:"@_stub_#{fw}", stub_class.new) }
  end
end)

Bundler.require(*Rails.groups)
require "thecore_backend_commons"

module Dummy
  class Application < Rails::Application
    config.load_defaults Rails::VERSION::STRING.to_f

    config.eager_load = false

    initializer "dummy.preload_stubs", before: :run_load_hooks do
      # In development they are autoloaded, as in a host: what is required here never reloads (BC-090).
      next if Rails.env.development?

      require File.expand_path("../app/models/application_record", __dir__)
      # Defined before DefaultModuleRegistry's hook exists, as a model a host requires during boot:
      # it gets this gem's concerns from the catch-up (BC-063, BC-064).
      require File.expand_path("../lib/early_records", __dir__)
      require File.expand_path("../app/models/ability", __dir__)
      require File.expand_path("../app/channels/application_cable/connection", __dir__)
    end
  end
end
