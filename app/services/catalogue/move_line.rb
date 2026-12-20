module Catalogue
  # "This isn't that": one purchase line moves to the product a member names
  # (made if the household has never bought it). A product left with no lines
  # is removed, unless a merge points at it.
  class MoveLine
    def self.call(line:, name:)
      household = line.household
      Product.transaction do
        was = line.product
        # Deliberately not through an alias: the member is naming the product.
        key = Naming.key(name)
        raise Error, "Name the item this was." if key.blank?
        product = household.products.find_by(key: key) || household.products.create!(key: key,
          name: Naming.display(name), aisle: Groceries::Aisles.suggest(name))
        CurateJob.later(household.id) if product.previously_new_record?
        line.update!(product: product)
        was.destroy! if was.id != product.id && !was.purchase_lines.exists? && !was.aliases.exists?
        product
      end
    end
  end
end
