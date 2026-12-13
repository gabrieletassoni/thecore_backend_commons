# push_messages.push_subscriber_id -> push_subscribers ON DELETE CASCADE (BC-031, #28). A message
# whose subscriber is gone (left by a delete that skipped callbacks) is deleted first, or the
# constraint could not be added. user_id and sender_user_id stay without a foreign key.
class AddPushSubscriberForeignKeyToPushMessages < ActiveRecord::Migration[7.2]
  def up
    execute <<~SQL.squish
      DELETE FROM push_messages
      WHERE NOT EXISTS (SELECT 1 FROM push_subscribers WHERE push_subscribers.id = push_messages.push_subscriber_id)
    SQL
    add_foreign_key :push_messages, :push_subscribers, column: :push_subscriber_id, on_delete: :cascade
  end

  def down
    remove_foreign_key :push_messages, column: :push_subscriber_id
  end
end
