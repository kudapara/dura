module Catalogue
  # Finds the household's product for a name, or makes it the first time the
  # thing is bought. A name that was merged into another product lands on
  # that product. One instance remembers what it has already looked up.
  class Products
    def initialize(household)
      @household = household
      @found = {}
    end

    # nil when the name has nothing to match on.
    def for(name)
      key = Naming.key(name)
      return if key.blank?
      @found[key] ||= existing(key)&.tap(&:touch) || create(key, name)
    end

    private
      def existing(key)
        @household.products.find_by(key: key) ||
          @household.product_aliases.includes(:product).find_by(key: key)&.product
      end

      def create(key, name)
        display = Naming.display(name)
        @household.products.create_or_find_by!(key: key) do |product|
          product.name = display
          product.aisle = Groceries::Aisles.suggest(display)
        end
      end
  end
end
