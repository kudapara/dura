module Catalogue
  # Everything Dura can say about one product in one currency, from the
  # household's own purchase lines: how often it is bought, what it costs,
  # where it is cheaper. Plain arithmetic on medians; nothing is predicted by
  # a model. Lines arrive oldest first.
  class ProductStats
    MIN_FOR_RHYTHM = 3
    RHYTHMS = { "staple" => "Staple", "regular" => "Regular", "occasional" => "Occasional", "one_off" => "One-off" }.freeze
    Shop = Data.define(:merchant, :unit_cents, :times)
    Saving = Data.define(:kind, :detail, :monthly_cents)

    attr_reader :product, :currency_code, :lines

    def initialize(product:, currency_code:, lines:, today:, history_days:)
      @product, @currency_code, @lines, @today, @history_days = product, currency_code, lines, today, history_days
    end

    def days = @days ||= lines.map(&:purchased_on).uniq.sort
    def times = days.size
    def first_on = days.first
    def last_on = days.last
    def total_cents(range = nil) = lines_in(range).sum(&:amount_cents)
    def times_in(range) = lines_in(range).map(&:purchased_on).uniq.size

    # The median number of days between purchases, once there are enough.
    def gap_days
      return @gap_days if defined?(@gap_days)
      @gap_days = times >= MIN_FOR_RHYTHM ? [ Stats.median(days.each_cons(2).map { |a, b| (b - a).to_i }).round, 1 ].max : nil
    end

    def due_on = gap_days && last_on + gap_days
    def due?(by = @today) = due_on.present? && due_on <= by

    def rhythm
      if times == 1 then "one_off"
      elsif gap_days.nil? || gap_days > 45 then "occasional"
      elsif gap_days <= 14 then "staple"
      else "regular"
      end
    end

    def rhythm_label = RHYTHMS.fetch(rhythm)

    def necessity = necessity_pair.first
    def necessity_suggested? = necessity_pair.last
    def necessity_label = Necessity::LABELS[necessity]

    # What one purchase usually costs: the median line, from printed prices
    # when there are any.
    def typical_cents
      @typical_cents ||= Stats.median((priced.presence || lines).map(&:amount_cents)).round
    end

    # Spend per 30 days over the last 90 (or over the household's history,
    # when that is shorter).
    def monthly_cents
      window = @history_days.clamp(30, 90)
      (total_cents((@today - window + 1)..@today) * 30.0 / window).round
    end

    # Price figures use printed prices of the pack bought most often, per unit.
    def basis
      @basis ||= begin
        groups = priced.group_by { Sizes.key(it.size) }
        groups.max_by { |_, rows| [ rows.size, rows.last.purchased_on ] }&.last || []
      end
    end

    def basis_size = basis.last&.size
    def unit_cents = basis.any? ? Stats.median(basis.map { unit(it) }).round : nil

    # How the price moved: the last three purchases against the three before,
    # as a fraction (0.12 = 12% up). nil until there are two on each side.
    def price_change
      return @price_change if defined?(@price_change)
      recent = basis.last(3)
      before = basis[0...-3].to_a.last(3)
      @price_change = if basis.size >= 4 && before.size >= 2 - (basis.size == 4 ? 1 : 0)
        was, now = Stats.median(before.map { unit(it) }), Stats.median(recent.map { unit(it) })
        was.positive? ? ((now - was) / was).round(3) : nil
      end
    end

    # The typical unit price at each shop it was bought from, cheapest first.
    def shops
      @shops ||= basis.select { it.merchant.present? }.group_by { it.merchant.downcase.squish }.map do |_, rows|
        Shop.new(merchant: rows.last.merchant, unit_cents: Stats.median(rows.map { unit(it) }).round, times: rows.size)
      end.sort_by(&:unit_cents)
    end

    def savings = [ cheaper_shop, bigger_pack, price_rise ].compact

    def units_per_month
      window = @history_days.clamp(30, 90)
      range = (@today - window + 1)..@today
      lines_in(range).sum { (it.quantity || 1).to_f } * 30.0 / window
    end

    private
      def necessity_pair = @necessity_pair ||= Necessity.for(product)
      def priced = @priced ||= lines.reject(&:estimated)
      def unit(line) = line.amount_cents / (line.quantity || 1).to_f
      def lines_in(range) = range ? lines.select { range.cover?(it.purchased_on) } : lines

      # The shop used most often against the cheapest one the household has used.
      def cheaper_shop
        return if shops.size < 2
        usual = shops.max_by(&:times)
        cheapest = shops.first
        return if usual == cheapest || cheapest.unit_cents > usual.unit_cents * 0.95
        Saving.new(kind: "shop", monthly_cents: ((usual.unit_cents - cheapest.unit_cents) * units_per_month).round,
          detail: { usual: usual, cheapest: cheapest })
      end

      # A larger pack the household has bought that costs less per gram or ml.
      def bigger_pack
        usual_amount, usual_unit = Sizes.measure(basis_size)
        return unless usual_amount&.positive?
        usual_rate = unit_cents / usual_amount
        best = priced.group_by { Sizes.key(it.size) }.filter_map do |_, rows|
          amount, measure = Sizes.measure(rows.last.size)
          next unless amount && measure == usual_unit && amount > usual_amount
          [ rows.last.size, Stats.median(rows.map { unit(it) }) / amount ]
        end.min_by(&:last)
        return unless best && best.last < usual_rate * 0.95
        Saving.new(kind: "pack", detail: { usual: basis_size, bigger: best.first },
          monthly_cents: ((usual_rate - best.last) * usual_amount * units_per_month).round)
      end

      def price_rise
        return unless price_change && price_change >= 0.05
        was = unit_cents / (1 + price_change)
        Saving.new(kind: "rise", detail: { change: price_change },
          monthly_cents: ((unit_cents - was) * units_per_month).round)
      end
  end
end
