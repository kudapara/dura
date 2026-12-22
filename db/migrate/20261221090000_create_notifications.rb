# Notifications (docs/brainstorms/2026-12-21-notifications-design.md).
#
# - notifications is the inbox: one row per person per event or bundle. It
#   holds ids and counts only (params), never rendered words: the text is
#   written when it is shown, from the live records, so an undone spend or a
#   deleted bill takes its words with it. `key` makes an event land once;
#   `bundle` is what later events of the same kind join (three spends in ten
#   minutes are one row). seen_at is "the person saw the toast in the app",
#   which is what stops a push; bumped_at is the last event that joined.
# - notification_preferences is one row per person per category. No row means
#   the default (push on).
# - users get quiet hours; memberships get a level and a timed mute, so one
#   household can be quietened without touching the others.
# - web_push_subscriptions get delivery health, and their endpoint and keys
#   are encrypted at rest from here on (the rows already there are encrypted
#   below).
class CreateNotifications < ActiveRecord::Migration[8.1]
  class Subscription < ActiveRecord::Base
    self.table_name = "web_push_subscriptions"
  end

  def up
    create_table :notifications do |t|
      t.references :user, null: false, foreign_key: { on_delete: :cascade }, index: false
      t.references :household, foreign_key: { on_delete: :cascade }
      t.references :actor, foreign_key: { to_table: :users, on_delete: :nullify }
      t.string :kind, null: false
      t.string :subject_type
      t.bigint :subject_id
      t.string :key, null: false
      t.string :bundle
      t.jsonb :params, null: false, default: {}
      t.integer :count, null: false, default: 1
      t.datetime :bumped_at, null: false
      t.datetime :seen_at
      t.datetime :read_at
      t.datetime :pushed_at
      t.datetime :held_until
      t.datetime :opened_at
      t.timestamps
    end
    add_index :notifications, %i[user_id key], unique: true
    add_index :notifications, %i[user_id created_at]
    add_index :notifications, %i[user_id bundle created_at], where: "bundle IS NOT NULL"
    add_index :notifications, %i[subject_type subject_id]

    create_table :notification_preferences do |t|
      t.references :user, null: false, foreign_key: { on_delete: :cascade }, index: false
      t.string :category, null: false
      t.boolean :push, null: false, default: true
      t.jsonb :options, null: false, default: {}
      t.timestamps
    end
    add_index :notification_preferences, %i[user_id category], unique: true

    add_column :users, :quiet_hours_enabled, :boolean, null: false, default: true
    add_column :users, :quiet_hours_start, :string, null: false, default: "21:00"
    add_column :users, :quiet_hours_end, :string, null: false, default: "07:00"

    add_column :memberships, :notifications_level, :string, null: false, default: "all"
    add_column :memberships, :notifications_muted_until, :datetime
    add_check_constraint :memberships, "notifications_level IN ('all', 'needs_me', 'none')", name: "memberships_notifications_level"

    add_column :web_push_subscriptions, :last_delivered_at, :datetime
    add_column :web_push_subscriptions, :failure_count, :integer, null: false, default: 0
    change_column :web_push_subscriptions, :p256dh, :text
    change_column :web_push_subscriptions, :auth, :text
    encrypt_subscriptions
  end

  def down
    decrypt_subscriptions
    change_column :web_push_subscriptions, :p256dh, :string
    change_column :web_push_subscriptions, :auth, :string
    remove_column :web_push_subscriptions, :failure_count
    remove_column :web_push_subscriptions, :last_delivered_at
    remove_check_constraint :memberships, name: "memberships_notifications_level"
    remove_column :memberships, :notifications_muted_until
    remove_column :memberships, :notifications_level
    remove_column :users, :quiet_hours_end
    remove_column :users, :quiet_hours_start
    remove_column :users, :quiet_hours_enabled
    drop_table :notification_preferences
    drop_table :notifications
  end

  private
    FIELDS = %i[endpoint p256dh auth].freeze

    # Raw rows in, ciphertext out: the model's own attribute types do the
    # work, so this stays right if the encryption settings change.
    def encrypt_subscriptions
      Subscription.reset_column_information
      Subscription.find_each do |row|
        values = FIELDS.index_with { |field| WebPushSubscription.type_for_attribute(field).serialize(row[field]) }
        Subscription.where(id: row.id).update_all(values)
      end
    end

    def decrypt_subscriptions
      Subscription.find_each do |row|
        values = FIELDS.index_with { |field| WebPushSubscription.type_for_attribute(field).deserialize(row[field]) }
        Subscription.where(id: row.id).update_all(values)
      end
    end
end
