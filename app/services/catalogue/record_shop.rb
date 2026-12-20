module Catalogue
  # Purchase lines for a shop finished from a shopping list: each ticked item
  # becomes a line on the spend. There is no printed price, so an item's
  # amount is its estimate scaled until the lines add up to what was paid,
  # and every line is marked estimated. An item ticked from a confirmed
  # receipt is left out: that receipt already recorded it.
  class RecordShop
    def self.call(entry:, items:) = new(entry, items).call

    def initialize(entry, items)
      @entry = entry
      @household = entry.household
      @items = items.reject(&:receipt_scan_id)
    end

    def call
      return [] if @items.empty? || @entry.spend.nil?
      products = Products.new(@household)
      PurchaseLine.transaction do
        @items.zip(amounts).filter_map do |item, cents|
          next unless cents.positive?
          described = Naming.parse([ item.name, item.quantity ].compact.join(" ")) or next
          product = products.for(Naming.parse(item.name)&.product || described.product) or next
          PurchaseLine.create!(
            household: @household, product: product, entry: @entry, grocery_item: item, source: "list",
            name: item.name, purchased_on: @entry.occurred_at.in_time_zone(@household.zone).to_date,
            quantity: described.quantity || whole_number(item.quantity), size: described.size,
            amount_cents: cents, estimated: true, currency_code: @entry.spend.cash_envelope.currency_code
          )
        end
      end
    end

    private
      # An item with no estimate weighs what the others do on average.
      def amounts
        known = @items.filter_map(&:estimate_cents).select(&:positive?)
        fallback = known.any? ? known.sum / known.size : 1
        Shares.split(@entry.spend.amount_cents, @items.map { |i| i.estimate_cents.to_i.positive? ? i.estimate_cents : fallback })
      end

      def whole_number(quantity)
        quantity.to_s.match?(/\A\d{1,3}\z/) && quantity.to_i.positive? ? quantity.to_i : nil
      end
  end
end
