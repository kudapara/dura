module Catalogue
  # The household's purchase history, product by product (ProductStats), and
  # the questions asked of it: what is due, what a shop would cost, what could
  # be cut, how much of an envelope's spend is itemised. Every figure is the
  # household's own records. Only live lines count.
  class Stats
    Due = Data.define(:stats, :estimate_cents)
    Coverage = Data.define(:itemised_cents, :spent_cents) do
      def share = spent_cents.positive? ? (itemised_cents.to_f / spent_cents).clamp(0, 1) : nil
    end

    def self.median(values)
      sorted = values.sort
      return 0 if sorted.empty?
      mid = sorted.size / 2
      sorted.size.odd? ? sorted[mid].to_f : (sorted[mid - 1] + sorted[mid]) / 2.0
    end

    attr_reader :household, :today

    def initialize(household, today: household.today)
      @household = household
      @today = today
    end

    # One ProductStats per product and currency, biggest spender first.
    def products
      @products ||= begin
        catalogue = Product.where(household_id: household.id).index_by(&:id)
        history = first_on ? (today - first_on).to_i + 1 : 0
        lines.group_by { [ it.product_id, it.currency_code ] }.map do |(product_id, code), rows|
          ProductStats.new(product: catalogue.fetch(product_id), currency_code: code, lines: rows, today: today, history_days: history)
        end.sort_by { [ -it.total_cents, it.product.name ] }
      end
    end

    def for(product) = products.select { it.product.id == product.id }

    def any? = lines.any?
    def first_on = lines.first&.purchased_on

    # Products whose usual gap has passed, or will have by `by`, most overdue first.
    def due(by: today)
      products.select { it.due?(by) }.sort_by(&:due_on).map { Due.new(stats: it, estimate_cents: it.typical_cents) }
    end

    # Nice-to-haves by what they cost a month, then every saving Dura can see.
    def nice_to_haves
      products.select { it.necessity == "nice" && it.monthly_cents.positive? }.sort_by { -it.monthly_cents }
    end

    def savings(kind)
      products.flat_map { |stats| stats.savings.select { it.kind == kind }.map { [ stats, it ] } }
        .select { |_, saving| saving.monthly_cents.positive? }.sort_by { |_, saving| -saving.monthly_cents }
    end

    # How much of the spend in a period is itemised, for one envelope or all.
    def coverage(range, envelope: nil)
      spends = household.spends.joins(:entry).merge(Entry.live).where(entries: { occurred_at: time_range(range) })
      spends = spends.where(budget_envelope_id: envelope.id) if envelope
      itemised = household.purchase_lines.where(entry_id: spends.select(:entry_id)).sum(:amount_cents)
      Coverage.new(itemised_cents: itemised, spent_cents: spends.sum(:amount_cents))
    end

    private
      def lines
        @lines ||= household.purchase_lines.live.order(:purchased_on, :id).to_a
      end

      def time_range(range)
        zone = household.zone
        zone.local(range.first.year, range.first.month, range.first.day)...(zone.local(range.last.year, range.last.month, range.last.day) + 1.day)
      end
  end
end
