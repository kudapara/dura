# The catalogue is kept tidy by AI when a household has it on
# (Catalogue::Curator): which names are the same thing, the aisle, and
# whether a thing looks like a need or a nice-to-have. suggested_necessity is
# the model's answer; products.necessity stays the member's own choice and
# always wins. curated_at: when the model last looked at this product.
class AddAiCurationToProducts < ActiveRecord::Migration[8.1]
  def change
    add_column :products, :suggested_necessity, :string
    add_column :products, :curated_at, :datetime
    add_check_constraint :products, "suggested_necessity IS NULL OR suggested_necessity IN ('need','nice')",
      name: "products_suggested_necessity"
    add_index :products, :household_id, where: "curated_at IS NULL", name: "index_products_to_curate"
  end
end
