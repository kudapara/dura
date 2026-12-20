module Catalogue
  # Writes the purchase lines of one confirmed receipt: every positive line
  # that went to an envelope becomes a line on the spend that paid for it,
  # pointing at the household's product for that thing (made here the first
  # time it is bought). Safe to call twice: a scan that already has lines is
  # left alone, which is also what makes the backfill restartable.
  class RecordReceipt
    def self.call(scan) = new(scan).call

    def initialize(scan)
      @scan = scan
      @household = scan.household
    end

    def call
      return [] unless @scan.confirmed?
      PurchaseLine.transaction do
        @scan.lock!
        next [] if PurchaseLine.exists?(receipt_scan_id: @scan.id)
        @scan.items.filter_map { |item| record(item) }
      end
    end

    private
      def record(item)
        return unless item.envelope_id && item.amount_cents.positive?
        spend = spends[item.envelope_id] or return
        described = describe(item) or return
        product = product_for(described.product) or return
        product.touch unless product.previously_new_record?
        PurchaseLine.create!(
          household: @household, product: product, entry: spend.entry, receipt_scan: @scan, source: "receipt",
          name: item.name, merchant: @scan.merchant, purchased_on: spend.entry.occurred_at.in_time_zone(@household.zone).to_date,
          quantity: described.quantity, size: described.size, amount_cents: item.amount_cents,
          currency_code: spend.cash_envelope.currency_code
        )
      end

      # The reader describes every line it reads and sets a quantity, so a
      # line with one and no product is a fee, not a thing. A line without a
      # quantity was never described (an older receipt, or typed by hand) and
      # is read from its name.
      def describe(item)
        return Naming.parse(item.name) if item.quantity.nil?
        return if item.product_name.blank?
        Naming::Parsed.new(product: Naming.display(item.product_name), size: item.size.presence, quantity: item.quantity)
      end

      def product_for(name)
        key = Naming.key(name)
        return if key.blank?
        products[key] ||= @household.products.create_or_find_by!(key: key) do |product|
          product.name = name
          product.aisle = Groceries::Aisles.suggest(name)
        end
      end

      def products = @products ||= {}

      # The spend each envelope's lines were recorded as. When a spend was
      # undone and recorded again, the newest one for that envelope.
      def spends
        @spends ||= @scan.spends.includes(:entry, :cash_envelope).order(:id).index_by(&:budget_envelope_id)
      end
  end
end
