# Shared shopping lists: what a household means to buy, before and during the
# shop. A list is a PLAN, never money: nothing here touches the ledger.
# Finishing the shop records an ordinary spend through Ledger::RecordSpend and
# only then marks the ticked items done (done_at, entry_id).
class CreateGroceryLists < ActiveRecord::Migration[8.1]
  def change
    create_table :grocery_lists do |t|
      t.references :household, null: false, foreign_key: { on_delete: :cascade }
      # The envelope the shop is paid from. Nullified if the envelope row goes
      # (envelopes are archived, not deleted, so this is belt and braces).
      t.references :envelope, foreign_key: { on_delete: :nullify }
      t.references :created_by, null: false, foreign_key: { to_table: :users }
      t.string :name, null: false
      t.datetime :archived_at
      t.timestamps
    end
    add_index :grocery_lists, [ :household_id, :archived_at ]
    add_check_constraint :grocery_lists, "char_length(name) BETWEEN 1 AND 60", name: "grocery_lists_name_length"

    create_table :grocery_items do |t|
      t.references :household, null: false, foreign_key: { on_delete: :cascade }
      t.references :grocery_list, null: false, foreign_key: { on_delete: :cascade }
      t.string :name, null: false
      t.string :quantity
      t.string :aisle, null: false, default: "other"
      # An estimate, never a quote. estimate_source says where it came from:
      # "history" (the household's own confirmed receipts) or "member".
      t.bigint :estimate_cents
      t.string :estimate_source
      t.references :added_by, null: false, foreign_key: { to_table: :users }
      t.references :claimed_by, foreign_key: { to_table: :users }
      t.datetime :claimed_at
      t.references :ticked_by, foreign_key: { to_table: :users }
      t.datetime :ticked_at
      # Ticked when a confirmed receipt scan listed it (Groceries::TickFromReceipt).
      t.references :receipt_scan, foreign_key: { on_delete: :nullify }
      # Set when the shop is finished (or the ticked items cleared): the item
      # leaves the open list and stays as history. entry_id is the spend.
      t.datetime :done_at
      t.references :entry, foreign_key: { on_delete: :nullify }
      t.timestamps
    end
    add_index :grocery_items, [ :grocery_list_id, :done_at ]
    add_check_constraint :grocery_items, "char_length(name) BETWEEN 1 AND 80", name: "grocery_items_name_length"
    add_check_constraint :grocery_items, "quantity IS NULL OR char_length(quantity) <= 40", name: "grocery_items_quantity_length"
    add_check_constraint :grocery_items,
      "aisle IN ('produce','dairy','meat','pantry','household','care','other')", name: "grocery_items_aisle"
    add_check_constraint :grocery_items, "estimate_cents IS NULL OR estimate_cents >= 0", name: "grocery_items_estimate_not_negative"
    add_check_constraint :grocery_items,
      "estimate_source IS NULL OR estimate_source IN ('history','member')", name: "grocery_items_estimate_source"
    add_check_constraint :grocery_items, "(ticked_at IS NULL) = (ticked_by_id IS NULL)", name: "grocery_items_ticked_pair"
    add_check_constraint :grocery_items, "(claimed_at IS NULL) = (claimed_by_id IS NULL)", name: "grocery_items_claimed_pair"
  end
end
