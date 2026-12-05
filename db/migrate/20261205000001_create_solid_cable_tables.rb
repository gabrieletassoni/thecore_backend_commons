# Solid Cable's table (solid_cable 4.1.0's db/cable_schema.rb), in the app's own database: no second
# database, no connects_to and no database.yml changes (thecore ADR 0017 stage 2, #11). The
# production adapter of every host's config/cable.yml (docs/agents/action-cable.md).
class CreateSolidCableTables < ActiveRecord::Migration[7.1]
  def change
    create_table "solid_cable_messages" do |t|
      t.binary "channel", limit: 1024, null: false
      t.binary "payload", limit: 536_870_912, null: false
      t.datetime "created_at", null: false
      t.integer "channel_hash", limit: 8, null: false
      t.index ["channel_hash"], name: "index_solid_cable_messages_on_channel_hash"
      t.index ["created_at"], name: "index_solid_cable_messages_on_created_at"
    end
  end
end
