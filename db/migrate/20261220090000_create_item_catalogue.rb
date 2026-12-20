# What a household buys, item by item (docs/brainstorms/2026-12-20-item-intelligence-requirements.md).
#
# products: the household's own catalogue, one row per thing it buys ("Bread",
# "Cooking oil"), whatever the brand, size or spelling on the slip.
# purchase_lines: one row per bought line, tied to the spend that paid for it.
# Records about a spend, never money: nothing here touches a balance.
class CreateItemCatalogue < ActiveRecord::Migration[8.1]
  def change
    create_table :products do |t|
      t.references :household, null: false, foreign_key: { on_delete: :cascade }
      t.string :name, null: false
      # Catalogue::Naming.key(name): the meaningful words, so "2 kg rice" and
      # "Rice" are one product in a household.
      t.string :key, null: false
      t.string :aisle, null: false, default: "other"
      t.timestamps
    end
    add_index :products, [ :household_id, :key ], unique: true
    add_check_constraint :products, "char_length(name) BETWEEN 1 AND 60", name: "products_name_length"
    add_check_constraint :products,
      "aisle IN ('produce','dairy','meat','pantry','household','care','other')", name: "products_aisle"

    create_table :purchase_lines do |t|
      t.references :household, null: false, foreign_key: { on_delete: :cascade }, index: false
      t.references :product, null: false, foreign_key: true
      # The spend that paid for it. A line counts only while that entry is live.
      t.references :entry, null: false, foreign_key: { on_delete: :cascade }
      t.references :receipt_scan, foreign_key: { on_delete: :nullify }
      t.string :source, null: false
      # The line as it was recorded ("Cooking oil 2L"), and the shop.
      t.string :name, null: false
      t.string :merchant
      t.date :purchased_on, null: false
      # Units bought and the pack size, when known. amount_cents is the whole line.
      t.decimal :quantity, precision: 10, scale: 3
      t.string :size
      t.bigint :amount_cents, null: false
      t.string :currency_code, null: false
      t.timestamps
    end
    add_index :purchase_lines, [ :household_id, :product_id, :purchased_on ]
    add_check_constraint :purchase_lines, "amount_cents > 0", name: "purchase_lines_amount_positive"
    add_check_constraint :purchase_lines, "quantity IS NULL OR quantity > 0", name: "purchase_lines_quantity_positive"
    add_check_constraint :purchase_lines, "source IN ('receipt','list','manual')", name: "purchase_lines_source"

    # What the reader suggested for a line, kept until the receipt is confirmed.
    add_column :receipt_scan_items, :product_name, :string
    add_column :receipt_scan_items, :quantity, :decimal, precision: 10, scale: 3
    add_column :receipt_scan_items, :size, :string
  end
end
