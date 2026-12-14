module Gamification
  # Single registry of stamps (PRD F10). Each stamp is a key, emoji, name and an
  # earned?(household) predicate. Order is display order.
  module Stamps
    # The line icon each stamp shows in the app (app/assets/images/icons).
    # The emoji stays for the share card and old clients.
    ICONS = {
      "table_ready" => "ticket", "first_stuffing" => "envelope-simple", "receipt_keeper" => "receipt",
      "square_deal" => "handshake", "piggy_halfway" => "piggy-bank", "steady_month" => "calendar-check",
      "all_squared_up" => "link-simple", "counted_and_correct" => "target", "two_person_team" => "users-three",
      "exchange_hawk" => "binoculars"
    }.freeze

    Definition = Data.define(:key, :emoji, :name, :predicate) do
      def earned?(household) = predicate.call(household)
      def icon = ICONS.fetch(key, "seal-check")
    end

    def self.define(key, emoji, name, &predicate)
      Definition.new(key: key, emoji: emoji, name: name, predicate: predicate)
    end

    def self.live_entries(h) = h.entries.where(voided_at: nil, reversed_entry_id: nil)

    ALL = [
      define("table_ready", "🎟️", "Table ready") do |h|
        h.memberships.joins(:user).where.not(users: { tour_completed_at: nil }).exists?
      end,
      define("first_stuffing", "✉️", "First stuffing") { |h| live_entries(h).where(kind: "cash_in").exists? },
      define("receipt_keeper", "🧾", "Receipt keeper (5)") do |h|
        live_entries(h).joins(:receipts_attachments).distinct.count >= 5
      end,
      define("square_deal", "🤝", "Square deal") { |h| live_entries(h).where(kind: "settle").exists? },
      define("piggy_halfway", "🐷", "Piggy halfway") do |h|
        piggy = h.piggy
        piggy && piggy.goal_cents.positive? && piggy.balance_cents * 2 >= piggy.goal_cents
      end,
      define("steady_month", "🧘", "Steady month") do |h|
        snap = Ledger::Snapshot.new(h)
        spends = h.spends.joins(:entry).where(entries: { voided_at: nil, occurred_at: snap.range }).count
        spends >= 10 && snap.spendable.all? { |e| !e.budget? || snap.spent_cents(e) <= e.monthly_budget_cents }
      end,
      define("all_squared_up", "🪢", "All squared up") do |h|
        live_entries(h).where(kind: "settle").exists? && Ious::Calculator.new(h).call.empty?
      end,
      define("counted_and_correct", "🎯", "Counted and correct") { |h| h.cash_counts.matching.count >= 3 },
      define("two_person_team", "👫", "Two-person team") do |h|
        tz = h.class.connection.quote(h.time_zone)
        live_entries(h).group(Arel.sql("date_trunc('week', entries.occurred_at AT TIME ZONE 'UTC' AT TIME ZONE #{tz})"))
          .having("COUNT(DISTINCT entries.created_by_id) >= 2").count.any?
      end,
      define("exchange_hawk", "🦅", "Exchange hawk") do |h|
        Gamification::Stamps.monthly_exchange(h).any? { |electronic, cost| electronic.positive? && cost * 100 < electronic * 3 }
      end
    ].freeze

    def self.find(key) = ALL.find { |s| s.key == key.to_s }

    # [[electronic_cents, exchange_cost_cents], ...] per household month, from
    # cash-ins wholly in the home currency (amounts never cross currencies).
    def self.monthly_exchange(h)
      tz = h.class.connection.quote(h.time_zone)
      shift = (h.month_start_day.to_i - 1).clamp(0, 27)
      bucket = "date_trunc('month', (entries.occurred_at AT TIME ZONE 'UTC' AT TIME ZONE #{tz}) - interval '#{shift} days')"
      h.cash_ins.joins(:entry).where(entries: { voided_at: nil })
        .where(currency_code: h.currency_code, electronic_currency_code: h.currency_code).group(Arel.sql(bucket))
        .pluck(Arel.sql("SUM(cash_ins.electronic_cents)"), Arel.sql("SUM(cash_ins.electronic_cents - cash_ins.cash_cents)"))
    end
  end
end
