# frozen_string_literal: true

require 'test_helper'

module ThecoreBackendCommons
  # DefaultModuleRegistry's rules on registration order, re-registration, reset! and abstract
  # classes (BC-060..BC-062); the main scenarios are in default_module_registry_test.rb.
  class DefaultModuleRegistryRulesTest < ActiveSupport::TestCase
    private

    # A named model class (ActiveRecord's inspect needs a name).
    def anon_model(superclass, name)
      Class.new(superclass).tap { |klass| ThecoreBackendCommons.const_set("#{name}#{SecureRandom.hex(3)}", klass) }
    end

    test 'BC-060 registering the same module again keeps the first applies_to' do
      mod = Module.new
      DefaultModuleRegistry.register(mod, applies_to: ->(_klass) { false })
      DefaultModuleRegistry.register(mod, applies_to: ->(_klass) { true })

      klass = anon_model(ApplicationRecord, 'ThecoreBackendCommonsFirstApplicesToKept')
      DefaultModuleRegistry.apply_to(klass)

      assert_not klass.include?(mod)
    end

    test 'BC-061 modules are included in registration order, before the class body runs' do
      marker = anon_model(ApplicationRecord, 'ThecoreBackendCommonsOrderMarker')
      marker.abstract_class = true
      first = Module.new
      second = Module.new
      DefaultModuleRegistry.register(first, applies_to: ->(klass) { klass < marker })
      DefaultModuleRegistry.register(second, applies_to: ->(klass) { klass < marker })
      seen_in_body = nil

      probe = Class.new(marker) { seen_in_body = include?(first) && include?(second) }

      assert seen_in_body
      assert_operator probe.ancestors.index(second), :<, probe.ancestors.index(first)
    end

    test 'BC-062 reset! forgets the registrations but uninstalls nothing' do
      saved = DefaultModuleRegistry.send(:entries).dup
      registered = DefaultModuleRegistry.registered?(BaseApplicationRecordConcern)
      loaded = PushSubscriber

      DefaultModuleRegistry.reset!

      assert registered
      assert_not DefaultModuleRegistry.registered?(BaseApplicationRecordConcern)
      assert ApplicationRecord.singleton_class.ancestors.include?(DefaultModuleRegistry::InheritedHook)
      assert loaded.include?(BaseApplicationRecordConcern)
    ensure
      DefaultModuleRegistry.instance_variable_set(:@entries, saved)
    end

    test 'BC-062 apply_to never includes a module already in the ancestors, nor anything into an abstract class' do
      abstract = anon_model(ApplicationRecord, 'ThecoreBackendCommonsAbstractProbe')
      abstract.abstract_class = true
      late = Module.new
      DefaultModuleRegistry.register(late, applies_to: ->(klass) { klass <= abstract })

      assert_same abstract, DefaultModuleRegistry.apply_to(abstract)
      assert_not abstract.include?(late)

      before = PushSubscriber.ancestors.count(BaseApplicationRecordConcern)
      DefaultModuleRegistry.apply_to(PushSubscriber)
      assert_equal before, PushSubscriber.ancestors.count(BaseApplicationRecordConcern)
    end
  end
end
