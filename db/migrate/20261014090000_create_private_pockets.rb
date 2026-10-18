# Private pockets: a solo household owned by one user (pocket_owner_id),
# isolated by the same tenancy as every other household. Nobody else can be a
# member, it is never joinable and never the landing page.
#
# allowance_transfers links a shared household's allowance spend to the
# matching cash-in in the recipient's pocket, so undoing one undoes both.
# Every FK cascades like the other tenant tables: deleting either household
# drops the link and leaves the other side's entry as a plain spend/cash-in.
class CreatePrivatePockets < ActiveRecord::Migration[8.1]
  def change
    add_reference :households, :pocket_owner, foreign_key: { to_table: :users, on_delete: :cascade },
      index: { unique: true }

    create_table :allowance_transfers do |t|
      t.references :household, null: false, foreign_key: { on_delete: :cascade }
      t.references :pocket, null: false, foreign_key: { to_table: :households, on_delete: :cascade }
      t.references :recipient, null: false, foreign_key: { to_table: :users, on_delete: :cascade }
      t.references :spend_entry, null: false, foreign_key: { to_table: :entries, on_delete: :cascade }, index: { unique: true }
      t.references :cash_in_entry, null: false, foreign_key: { to_table: :entries, on_delete: :cascade }, index: { unique: true }
      t.references :created_by, null: false, foreign_key: { to_table: :users, on_delete: :cascade }
      t.bigint :amount_cents, null: false
      t.timestamps
    end
    add_check_constraint :allowance_transfers, "amount_cents > 0", name: "allowance_transfers_positive"
    add_check_constraint :allowance_transfers, "household_id <> pocket_id", name: "allowance_transfers_distinct_books"
  end
end
