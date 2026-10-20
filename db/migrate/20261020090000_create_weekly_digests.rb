# Weekly digest email (Monday morning household summary).
#
# users.weekly_digest_opted_out_at: null = subscribed (the default for every
# existing and new user); set by the one-click unsubscribe link or Settings.
#
# weekly_digests records one send per household, member and week. The unique
# index is the idempotency guard: a retried or double-enqueued job inserts the
# row before delivering, so the second attempt hits RecordNotUnique and skips.
# Both FKs cascade like the other tenant tables.
class CreateWeeklyDigests < ActiveRecord::Migration[8.1]
  def change
    add_column :users, :weekly_digest_opted_out_at, :datetime

    create_table :weekly_digests do |t|
      t.references :household, null: false, foreign_key: { on_delete: :cascade }, index: false
      t.references :user, null: false, foreign_key: { on_delete: :cascade }
      t.date :period_start, null: false
      t.datetime :sent_at, null: false
      t.timestamps
    end
    add_index :weekly_digests, %i[household_id user_id period_start], unique: true, name: "index_weekly_digests_once_per_week"
  end
end
