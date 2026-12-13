# frozen_string_literal: true

require 'test_helper'

# BC-031: the push tables, as the engine's migrations build them.
class PushTablesTest < ActiveSupport::TestCase
  MIGRATIONS = File.expand_path('../../db/migrate', __dir__)

  delegate :connection, to: :'ActiveRecord::Base'

  test 'BC-031 push_messages.push_subscriber_id references push_subscribers ON DELETE CASCADE' do
    foreign_key = connection.foreign_keys(:push_messages).find { |fk| fk.column == 'push_subscriber_id' }

    assert foreign_key, 'no foreign key on push_messages.push_subscriber_id'
    assert_equal ['push_subscribers', :cascade], [foreign_key.to_table, foreign_key.on_delete]
  end

  test 'BC-031 user_id and sender_user_id have no foreign key' do
    assert_empty connection.foreign_keys(:push_subscribers)
    assert_not(connection.foreign_keys(:push_messages).any? { |fk| fk.column == 'sender_user_id' })
  end

  test 'BC-031 deleting a subscriber row deletes its messages in the database' do
    subscriber = PushSubscriber.subscribe_for(create_user, endpoint: 'https://example.com/push/fk')
    message = PushMessage.create!(push_subscriber: subscriber, title: 'Hi', body: 'Hello')

    PushSubscriber.where(id: subscriber.id).delete_all

    assert_not PushMessage.exists?(message.id)
  end

  test 'BC-031 the migration deletes orphan messages before adding the foreign key' do
    migration = foreign_key_migration
    migration.migrate(:down)
    subscriber = PushSubscriber.subscribe_for(create_user, endpoint: 'https://example.com/push/kept')
    kept = PushMessage.create!(push_subscriber: subscriber, title: 'Kept', body: 'Hello')
    connection.execute(<<~SQL.squish)
      INSERT INTO push_messages (push_subscriber_id, title, body, message_type, created_at, updated_at)
      VALUES (#{subscriber.id + 1_000_000}, 'Orphan', 'Hello', 'communication', now(), now())
    SQL

    migration.migrate(:up)

    assert_equal [kept.id], PushMessage.pluck(:id)
    assert(connection.foreign_keys(:push_messages).any? { |fk| fk.column == 'push_subscriber_id' })
  end

  private

  def foreign_key_migration
    file = Dir[File.join(MIGRATIONS, '*_add_push_subscriber_foreign_key_to_push_messages.rb')].first
    assert file, 'no migration adding the foreign key'
    require file
    AddPushSubscriberForeignKeyToPushMessages.new.tap { |m| m.verbose = false }
  end
end
