module Groceries
  # Change an open item's name, quantity, aisle or estimate. Who added,
  # claimed or ticked it is never editable here.
  class EditItem
    FIELDS = %i[name quantity aisle estimate].freeze

    def self.call(item:, attributes:)
      raise Groceries::Error, "That one was already bought." if item.done?
      attributes = attributes.to_h.symbolize_keys.slice(*FIELDS)
      if attributes.key?(:aisle) && !Aisles.valid?(attributes[:aisle])
        raise Groceries::Error, "Pick an aisle from the list."
      end
      item.update!(attributes)
      Broadcaster.after_commit(item.grocery_list)
      item
    end
  end
end
