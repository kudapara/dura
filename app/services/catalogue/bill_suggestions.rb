module Catalogue
  # Things bought so steadily they look like a bill: at least three times,
  # a week or a month apart each time, for about the same amount. Offered
  # once: a product the household said "not a bill" to, or that an active
  # bill already names, is left out. A suggestion only; a member makes the bill.
  class BillSuggestions
    Suggestion = Data.define(:stats, :repeat, :amount_cents, :next_on)
    GAPS = { "weekly" => 6..8, "monthly" => 26..35 }.freeze

    def self.call(household, stats: Stats.new(household)) = new(household, stats).call

    def initialize(household, stats)
      @household, @stats = household, stats
    end

    def call
      dismissed = @household.bill_suggestion_dismissals.pluck(:product_id).to_set
      bills = @household.bills.where(archived_at: nil).pluck(:name)
      @stats.products.filter_map do |stats|
        next if dismissed.include?(stats.product.id)
        next if bills.any? { Groceries::Matcher.match?(stats.product.name, it) || Groceries::Matcher.match?(it, stats.product.name) }
        repeat = steady_repeat(stats) or next
        amount = steady_amount(stats) or next
        Suggestion.new(stats: stats, repeat: repeat, amount_cents: amount, next_on: stats.due_on)
      end
    end

    private
      def steady_repeat(stats)
        return if stats.times < ProductStats::MIN_FOR_RHYTHM
        gaps = stats.days.each_cons(2).map { |a, b| (b - a).to_i }
        GAPS.find { |_, range| gaps.all? { range.cover?(it) } }&.first
      end

      # One amount per purchase day, all within 15% of the usual.
      def steady_amount(stats)
        per_day = stats.lines.group_by(&:purchased_on).values.map { |rows| rows.sum(&:amount_cents) }
        usual = Stats.median(per_day)
        per_day.all? { (it - usual).abs <= usual * 0.15 } ? usual.round : nil
      end
  end
end
