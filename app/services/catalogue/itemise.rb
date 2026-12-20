module Catalogue
  # "What was this spend?": a member lists what a spend bought, with or
  # without amounts ("tomatoes 2.50", "onions"). Replaces what was listed by
  # hand before. Amounts given are kept as written; what is left of the spend
  # is shared between the items without one, and those are marked estimated.
  # A spend that came from a receipt or a finished list already has its lines.
  class Itemise
    Item = Data.define(:name, :amount_cents)
    MAX_ITEMS = 60

    def self.call(...) = new(...).call

    # items: [{ name:, amount_cents: }] (amount_cents nil when not given).
    def initialize(entry:, items:)
      @entry = entry
      @household = entry.household
      @items = Array(items).map { |i| Item.new(name: i[:name].to_s.squish.first(80), amount_cents: i[:amount_cents]) }
        .reject { |i| i.name.blank? }
    end

    # "tomatoes 2.50\nonions\nairtime 5" -> items. A trailing number is the amount.
    def self.parse(text)
      text.to_s.split(/[\n,;]+/).filter_map do |row|
        row = row.squish
        next if row.blank?
        if (m = row.match(/\A(.+?)\s+\$?(\d+(?:[.,]\d{1,2})?)\z/)) && !m[1].match?(/\A[\d\s]*\z/)
          { name: m[1], amount_cents: Money.parse(m[2]) }
        else
          { name: row, amount_cents: nil }
        end
      end
    end

    def call
      spend = @entry.spend
      raise Error, "Only a spend can be listed item by item." unless @entry.kind == "spend" && spend
      raise Error, "That spend was undone." unless @entry.reversible?
      raise Error, "List no more than #{MAX_ITEMS} items." if @items.size > MAX_ITEMS
      PurchaseLine.transaction do
        @entry.lock!
        if @entry.purchase_lines.where.not(source: "manual").exists?
          raise Error, "This spend already lists what was bought."
        end
        amounts = amounts_for(spend.amount_cents)
        @entry.purchase_lines.where(source: "manual").delete_all
        products = Products.new(@household)
        @items.zip(amounts).filter_map do |item, cents|
          next unless cents.positive?
          described = Naming.parse(item.name) or next
          product = products.for(described.product) or next
          PurchaseLine.create!(
            household: @household, product: product, entry: @entry, source: "manual", name: item.name,
            purchased_on: @entry.occurred_at.in_time_zone(@household.zone).to_date,
            quantity: described.quantity, size: described.size, amount_cents: cents,
            estimated: item.amount_cents.nil?, currency_code: spend.cash_envelope.currency_code
          )
        end
      end
    end

    private
      def amounts_for(total)
        given = @items.filter_map(&:amount_cents)
        raise Error, "An item's amount must be more than zero." if given.any? { |c| !c.is_a?(Integer) || c <= 0 }
        left = total - given.sum
        open = @items.count { |i| i.amount_cents.nil? }
        if left.negative? || (left < open)
          raise Error, "The items add up to more than the #{@household.format_money(total)} spent."
        end
        shares = Shares.split(left, Array.new(open, 1))
        @items.map { |i| i.amount_cents || shares.shift }
      end
  end
end
