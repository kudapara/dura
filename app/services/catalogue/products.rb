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
        product = @household.products.create_or_find_by!(key: key) do |new_product|
          new_product.name = display
          new_product.aisle = Groceries::Aisles.suggest(display)
        end
        curate_later
        product
      end

      # A new product is one nobody has looked at: ask the curator once the
      # purchase is committed, once per batch of new products.
      def curate_later
        return if @curating
        @curating = true
        household_id = @household.id
        ActiveRecord.after_all_transactions_commit { CurateJob.later(household_id) }
      end
  end
end
