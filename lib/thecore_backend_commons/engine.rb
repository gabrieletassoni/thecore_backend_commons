module ThecoreBackendCommons
  class Engine < ::Rails::Engine
    # BaseApplicationRecordConcern and ThecoreBackendCommonsUserConcern reach every model as it is
    # defined, through DefaultModuleRegistry, so the app behaves the same with or without eager
    # loading (GitHub #7; until 3.13 a post-boot scan only reached the models already loaded).
    #
    # Registered from a to_prepare block added after every railtie's config/initializers
    # (after: :load_config_initializers matches all of them): to_prepare blocks run in the order they
    # were added, so these two are registered, and therefore included, after the other gems' default
    # modules. That matters because some of them set json_attrs without merging (model_driven_api's
    # ModelDrivenApiDefaultJsonAttrs: `{ except: [] }`), while BaseApplicationRecordConcern merges its
    # methods into whatever is there. A model's own concern, in its class body, still comes last.
    #
    # A model already defined when the hook arrives (one required explicitly during boot, as the
    # dummy app does with User) gets these two modules at once, after its body, as before 3.14,
    # through DefaultModuleRegistry.apply_to(only:), parents before children (an STI child must
    # inherit the module, not include it a second time).
    OWN_DEFAULT_MODULES = {
      "BaseApplicationRecordConcern" => ->(klass) { klass.name.present? && !klass.name.start_with?("ActiveStorage::", "ActionText::") },
      "ThecoreBackendCommonsUserConcern" => ->(klass) { klass.name == "User" },
    }.freeze

    initializer "thecore_backend_commons.default_modules", after: :load_config_initializers do |app|
      app.config.to_prepare do
        already_defined = ApplicationRecord.descendants.sort_by { |klass| klass.ancestors.size }
        OWN_DEFAULT_MODULES.each do |module_name, applies_to|
          mod = module_name.constantize
          ThecoreBackendCommons::DefaultModuleRegistry.register(mod, applies_to: applies_to)
          already_defined.each { |klass| ThecoreBackendCommons::DefaultModuleRegistry.apply_to(klass, only: mod) }
        end
      end
    end
  end
end
