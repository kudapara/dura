module Catalogue
  # "These are the same thing": every purchase line of one product moves to
  # another, the merged name is remembered as an alias so later receipts
  # follow it, and the emptied product goes.
  class Merge
    def self.call(from:, into:)
      raise Error, "Pick a different item to merge into." if from.id == into.id
      raise Error, "Those items belong to different households." if from.household_id != into.household_id
      Product.transaction do
        Product.where(id: [ from.id, into.id ]).order(:id).lock.load
        PurchaseLine.where(product_id: from.id).update_all(product_id: into.id, updated_at: Time.current)
        ProductAlias.where(product_id: from.id).update_all(product_id: into.id, updated_at: Time.current)
        BillSuggestionDismissal.where(product_id: from.id).delete_all
        key = from.key
        from.reload.destroy!
        ProductAlias.create_or_find_by!(household_id: into.household_id, key: key) { it.product = into }
        into.touch
      end
      into
    end
  end
end
