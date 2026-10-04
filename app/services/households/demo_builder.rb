module Households
  # The prototype's "sample month", recorded through the real ledger services.
  class DemoBuilder
    def self.call(...) = new(...).call

    def initialize(user:)
      @user = user
    end

    def call
      household = Setup.call(user: @user, name: "Sample household", demo: true,
        envelope_names: Envelope::PRESETS.first(5).map(&:first), goal_name: "Emergency fund", goal_cents: 40_000)
      envs = household.envelopes.spendable.ordered.index_by(&:name)
      g, t, gas, air, school = envs.values_at("Groceries", "Transport", "Gas", "Airtime & data", "School")
      piggy = household.piggy
      sources = household.funding_sources.index_by(&:name)

      range = household.month_range
      now = Time.current
      days = [ ((now - range.begin) / 1.day).floor, 1 ].max
      at = ->(k) { [ range.begin + (days * k).floor.days + 10.hours, now - 1.hour ].min }

      ctx = { household: household, user: @user }
      quiet = ->(service, **args) { service.new(**ctx, **args).send(:silently).call }

      quiet.(Ledger::RecordCashIn, funding_source_id: sources["Payoneer"].id, electronic_cents: 42_000, cash_cents: 40_000,
        occurred_at: at.(0), splits: { g.id => 13_000, t.id => 6_000, gas.id => 2_500, air.id => 3_000, school.id => 5_500, piggy.id => 10_000 })
      spend = ->(k, env, cents, note, from = env) {
        quiet.(Ledger::RecordSpend, budget_envelope_id: env.id, cash_envelope_id: from.id, amount_cents: cents, note: note, occurred_at: at.(k))
      }
      spend.(0.08, g, 2_350, "Bread, eggs, milk")
      spend.(0.12, t, 400, "Kombi to town")
      spend.(0.15, air, 1_000, "Data bundle")
      spend.(0.2, g, 1_400, "Tomatoes & veg at Mbare", t)
      spend.(0.28, gas, 1_200, "Gas refill 1.2kg")
      spend.(0.33, t, 400, "Kombi to town")
      spend.(0.4, g, 3_100, "Groceries at Bon Marche")
      spend.(0.45, school, 2_000, "Exercise books & stationery")
      spend.(0.5, t, 600, "Taxi with shopping")
      spend.(0.55, g, 900, "Mazoe & sugar", air)
      quiet.(Ledger::Settle, debtor_id: g.id, creditor_id: t.id, amount_cents: 1_400, occurred_at: at.(0.6))
      quiet.(Ledger::MoveCash, from_id: school.id, to_id: piggy.id, amount_cents: 2_000, occurred_at: at.(0.65))
      quiet.(Ledger::RecordCashIn, funding_source_id: sources["FNB"].id, electronic_cents: 10_000, cash_cents: 9_600,
        occurred_at: at.(0.7), splits: { g.id => 4_600, piggy.id => 5_000 })
      spend.(0.8, air, 800, "Airtime")
      spend.(0.9, g, 1_800, "Mealie meal 10kg")
      Gamification::Evaluator.new(household).call
      household
    end
  end
end
