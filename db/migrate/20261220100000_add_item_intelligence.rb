# The rest of item intelligence (docs/brainstorms/2026-12-20-item-intelligence-requirements.md):
# lines without a receipt, remembered merges, need / nice-to-have, and the
# bill suggestions a household turned down.
class AddItemIntelligence < ActiveRecord::Migration[8.1]
  def change
    # A line from a finished shopping list or a typed list of items has no
    # printed price: its amount is a share of the spend. Estimated amounts
    # count toward how often a thing is bought, never toward its price.
    add_column :purchase_lines, :estimated, :boolean, null: false, default: false
    add_reference :purchase_lines, :grocery_item, foreign_key: { on_delete: :nullify }

    # A member's own choice. NULL means nobody has said: Dura then suggests
    # one (Catalogue::Necessity) and never stores the suggestion.
    add_column :products, :necessity, :string
    add_check_constraint :products, "necessity IS NULL OR necessity IN ('need','nice')", name: "products_necessity"

    # A merge, remembered: a name that used to be its own product now lands
    # on the product it was merged into.
    create_table :product_aliases do |t|
      t.references :household, null: false, foreign_key: { on_delete: :cascade }, index: false
      t.references :product, null: false, foreign_key: { on_delete: :cascade }
      t.string :key, null: false
      t.timestamps
    end
    add_index :product_aliases, [ :household_id, :key ], unique: true

    # "Not a bill": a suggestion the household declined is not made again.
    create_table :bill_suggestion_dismissals do |t|
      t.references :household, null: false, foreign_key: { on_delete: :cascade }, index: false
      t.references :product, null: false, foreign_key: { on_delete: :cascade }
      t.timestamps
    end
    add_index :bill_suggestion_dismissals, [ :household_id, :product_id ], unique: true
  end
end
