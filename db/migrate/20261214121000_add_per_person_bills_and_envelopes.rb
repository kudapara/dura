# Whose a bill or an envelope is. Both are labels and filters inside one
# household, never a privacy boundary: every member still sees and may spend
# from every envelope.
#
#   bills.split            everyone (default: every member, equal shares),
#                          equal (the members in bill_shares, equal shares;
#                          one row is one member's responsibility) or custom
#                          (bill_shares.share_cents, adding up to the amount).
#   envelopes.owner_id     the member who keeps it; null is "everyone's".
#   memberships.*          per person, per household: the member filter the
#                          Bills page and the table remember, which bills
#                          reminders go out for, and what the calendar feed holds.
class AddPerPersonBillsAndEnvelopes < ActiveRecord::Migration[8.1]
  def change
    add_column :bills, :split, :string, null: false, default: "everyone"
    add_check_constraint :bills, "split IN ('everyone','equal','custom')", name: "bills_split"

    create_table :bill_shares do |t|
      t.references :household, null: false, foreign_key: { on_delete: :cascade }
      t.references :bill, null: false, foreign_key: { on_delete: :cascade }
      t.references :user, null: false, foreign_key: { on_delete: :cascade }
      t.bigint :share_cents
      t.timestamps
    end
    add_index :bill_shares, [ :bill_id, :user_id ], unique: true
    add_check_constraint :bill_shares, "share_cents IS NULL OR share_cents >= 0", name: "bill_shares_share_not_negative"

    add_reference :envelopes, :owner, null: true, foreign_key: { to_table: :users, on_delete: :nullify }

    add_column :memberships, :member_filter, :string, null: false, default: "all"
    add_column :memberships, :bill_reminder_scope, :string, null: false, default: "mine"
    add_column :memberships, :calendar_scope, :string, null: false, default: "all"
    add_check_constraint :memberships, "bill_reminder_scope IN ('mine','all')", name: "memberships_bill_reminder_scope"
    add_check_constraint :memberships, "calendar_scope IN ('mine','all')", name: "memberships_calendar_scope"
  end
end
