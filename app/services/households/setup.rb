module Households
  # Onboarding (PRD F1): household + preset envelopes + exactly one piggy +
  # default funding sources + owner membership.
  class Setup
    def self.call(...) = new(...).call

    # The currencies onboarding offers as one tap: symbol => ISO code.
    CURRENCIES = { "$" => "USD", "ZiG" => "ZWG", "R" => "ZAR", "P" => "BWP" }.freeze

    def initialize(user:, name:, envelope_names:, goal_name: nil, goal_cents: 0, demo: false, currency_symbol: nil, time_zone: nil)
      @user, @name, @envelope_names, @goal_name, @goal_cents, @demo = user, name, envelope_names, goal_name, goal_cents, demo
      @currency_symbol = currency_symbol.presence_in(CURRENCIES.keys)
      @time_zone = time_zone.presence if time_zone.present? && ActiveSupport::TimeZone[time_zone.to_s]
    end

    def call
      Household.transaction do
        household = Household.create!(name: @name.presence || "Our household", demo: @demo,
          **{ currency_symbol: @currency_symbol, currency_code: CURRENCIES[@currency_symbol], time_zone: @time_zone }.compact)
        household.memberships.create!(user: @user, role: "owner")
        Envelope::PRESETS.select { |n, _, _| @envelope_names.include?(n) }.each_with_index do |(name, emoji, budget), i|
          household.envelopes.create!(name: name, emoji: emoji, monthly_budget_cents: budget * 100,
            color: Envelope::COLORS[i % Envelope::COLORS.size], position: i + 1)
        end
        household.envelopes.create!(name: "Piggy bank", kind: "piggy", color: Envelope::PIGGY_COLOR, position: 1000,
          goal_cents: @goal_cents.to_i.positive? ? @goal_cents : 30_000, goal_name: @goal_name.presence || "Emergency fund",
          goal_set_on: household.today)
        FundingSource::DEFAULTS.each { |n| household.funding_sources.create!(name: n) }
        household
      end
    end
  end
end
