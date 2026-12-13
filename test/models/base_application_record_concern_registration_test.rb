require "test_helper"

# BaseApplicationRecordConcern and ThecoreBackendCommonsUserConcern reach every model as it is
# defined (DefaultModuleRegistry), not through a post-boot scan of the models already loaded: the
# same app behaves the same with or without eager loading (GitHub #7). The models below are defined
# when this file loads, long after boot, like a model autoloaded on first use.

class LateDefinedModel < ApplicationRecord
  self.table_name = "push_subscribers"
end

module OwnJsonAttrs
  extend ActiveSupport::Concern

  included do
    self.json_attrs = ThecoreBackendCommons.smart_merge(json_attrs || {}, { methods: [:own_method], include: [:user] })
  end
end

class ModelWithOwnJsonAttrs < ApplicationRecord
  self.table_name = "push_subscribers"
  include OwnJsonAttrs
end

module ActiveStorage
  class ThecoreRegistrationProbe < ApplicationRecord
    self.table_name = "push_subscribers"
  end
end

module ActionText
  class ThecoreRegistrationProbe < ApplicationRecord
    self.table_name = "push_subscribers"
  end
end

# An abstract intermediate declared in its body (`self.abstract_class = true`) is seen by
# `inherited` before that line runs, so it does get the concern (a known limit of the registry,
# as of the old post-boot scan); what matters is that its concrete models get it exactly once.
class RegistrationAbstractBase < ApplicationRecord
  self.abstract_class = true
end

class RegistrationConcreteChild < RegistrationAbstractBase
  self.table_name = "push_subscribers"
end

class BaseApplicationRecordConcernRegistrationTest < ActiveSupport::TestCase
  DEFAULT_METHODS = %i[assets_paths rich_content_html].freeze

  test "BC-063 a model defined after boot gets the concern: rich content, assets, broadcasts, json_attrs methods" do
    assert LateDefinedModel.include?(BaseApplicationRecordConcern)
    assert LateDefinedModel.reflect_on_association(:rich_text_rich_content)
    assert LateDefinedModel.reflect_on_association(:assets_attachments)
    assert_includes LateDefinedModel._commit_callbacks.map(&:filter), :message_ok
  end

  test "BC-064 the concern's json_attrs methods survive another gem's default that overwrites json_attrs" do
    assert_equal({ except: [], methods: DEFAULT_METHODS }, LateDefinedModel.json_attrs)
  end

  test "BC-064 a model's own json_attrs concern merges on top of the defaults" do
    assert_equal({ except: [], methods: DEFAULT_METHODS + [:own_method], include: [:user] }, ModelWithOwnJsonAttrs.json_attrs)
  end

  test "BC-063 ActiveStorage and ActionText classes never get it" do
    assert_not ActiveStorage::ThecoreRegistrationProbe.include?(BaseApplicationRecordConcern)
    assert_not ActionText::ThecoreRegistrationProbe.include?(BaseApplicationRecordConcern)
  end

  test "BC-063 only User gets the user concern" do
    assert_not LateDefinedModel.include?(ThecoreBackendCommonsUserConcern)
    assert_not LateDefinedModel.reflect_on_association(:sent_push_messages)
  end

  test "BC-063 a concrete model under an abstract intermediate gets the concern once" do
    assert RegistrationConcreteChild.include?(BaseApplicationRecordConcern)
    assert_equal 1, RegistrationConcreteChild._commit_callbacks.count { |c| c.filter == :message_ok }
    assert_equal %i[assets_paths rich_content_html], RegistrationConcreteChild.json_attrs[:methods]
  end

  test "BC-063 running the to_prepare callbacks again, as a reload does, adds nothing twice" do
    ActiveSupport::Reloader.prepare!

    [LateDefinedModel, User].each do |model|
      assert_equal 1, model._commit_callbacks.count { |c| c.filter == :message_ok }, model.name
      assert_equal 1, model.ancestors.count(BaseApplicationRecordConcern), model.name
    end
    assert User.include?(ThecoreBackendCommonsUserConcern)
  end

  test "BC-063 an anonymous class neither gets it nor raises" do
    anonymous = Class.new(ApplicationRecord)

    assert_not anonymous.include?(BaseApplicationRecordConcern)
  end

  test "BC-063 ApplicationRecord itself never gets it" do
    assert_not ApplicationRecord.include?(BaseApplicationRecordConcern)
  end

  test "BC-063 User gets both the base concern and the user concern" do
    assert User.include?(BaseApplicationRecordConcern)
    assert User.include?(ThecoreBackendCommonsUserConcern)
    assert User.reflect_on_association(:sent_push_messages)
  end

  test "BC-063 in the Dummy app PushMessage, PushSubscriber and User get it, ThecoreSettings::Setting does not" do
    [PushMessage, PushSubscriber, User].each { |model| assert model.include?(BaseApplicationRecordConcern), model.name }
    assert_not ThecoreSettings::Setting.include?(BaseApplicationRecordConcern)
  end

  test "BC-063 classes defined before the hook get the concern once, parents before children" do
    assert EarlyParentRecord.include?(BaseApplicationRecordConcern)
    assert_equal 1, EarlyChildRecord.ancestors.count(BaseApplicationRecordConcern)
    assert_equal 1, EarlyChildRecord._commit_callbacks.count { |c| c.filter == :message_ok }
    assert_not EarlyParentRecord.include?(ThecoreBackendCommonsUserConcern)
  end

  test "BC-064 a class defined before the hook has only this gem's json_attrs methods" do
    assert_equal({ methods: DEFAULT_METHODS }, EarlyParentRecord.json_attrs)
  end
end
