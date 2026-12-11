# Bill reminders and the calendar feed.
#
# - users get the reminder preferences (on by default, like the weekly email;
#   one switch covers every household the person belongs to).
# - web_push_subscriptions is one browser/device install of the PWA. The
#   endpoint is a capability URL, so only its digest is indexed.
# - bill_reminders is the delivery log: one row per (due date, person, channel,
#   nudge) so a retry or a second job run can never nudge twice. snoozed_on is
#   the push notification's "Snooze to tomorrow"; sent_at empty + snoozed_on
#   reached means send it again.
# - memberships carry the private calendar feed token (a signed token, so no
#   secret is stored) and the amount opt-in.
class CreateBillReminders < ActiveRecord::Migration[8.1]
  def change
    add_column :users, :bill_reminder_opted_out_at, :datetime
    add_column :users, :bill_reminder_days_before, :integer, null: false, default: 3
    add_column :users, :bill_reminder_at, :string, null: false, default: "08:00"
    add_check_constraint :users, "bill_reminder_days_before BETWEEN 1 AND 14", name: "users_bill_reminder_days_before"

    create_table :web_push_subscriptions do |t|
      t.references :user, null: false, foreign_key: { on_delete: :cascade }
      t.text :endpoint, null: false
      t.string :endpoint_digest, null: false
      t.string :p256dh, null: false
      t.string :auth, null: false
      t.string :user_agent
      t.timestamps
    end
    add_index :web_push_subscriptions, :endpoint_digest, unique: true

    create_table :bill_reminders do |t|
      t.references :household, null: false, foreign_key: { on_delete: :cascade }
      t.references :user, null: false, foreign_key: { on_delete: :cascade }
      t.references :bill_occurrence, null: false, foreign_key: { on_delete: :cascade }
      t.string :channel, null: false
      t.string :kind, null: false
      t.datetime :sent_at
      t.date :snoozed_on
      t.timestamps
    end
    add_index :bill_reminders, %i[bill_occurrence_id user_id channel kind], unique: true,
      name: "index_bill_reminders_on_occurrence_user_channel_kind"
    add_index :bill_reminders, %i[user_id snoozed_on]
    add_check_constraint :bill_reminders, "channel IN ('email','push')", name: "bill_reminders_channel"
    add_check_constraint :bill_reminders, "kind IN ('early','one_day','day')", name: "bill_reminders_kind"

    add_column :memberships, :calendar_feed_token, :string
    add_column :memberships, :calendar_feed_revoked_at, :datetime
    add_column :memberships, :calendar_show_amounts, :boolean, null: false, default: false
  end
end
