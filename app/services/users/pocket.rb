module Users
  # A user's private pocket: a solo household for money that is theirs alone
  # (an allowance, say). Created lazily, copying currency, time zone and month
  # start from the household it is opened from, with one "Spending" envelope,
  # a piggy and an "Allowance" funding source.
  #
  # The user row is locked while looking up or creating, so two concurrent
  # first uses (the owner opening Private while a partner pays an allowance)
  # end up with one pocket. Safe inside an outer transaction.
  class Pocket
    ENVELOPE_NAME = "Spending".freeze
    FUNDING_SOURCES = [ "Allowance", "Other" ].freeze

    def self.find_or_create_for(user, like:)
      ApplicationRecord.transaction do
        User.where(id: user.id).lock.pick(:id)
        Household.find_by(pocket_owner_id: user.id) || create!(user, like)
      end
    end

    def self.create!(user, like)
      household = Household.create!(name: Household::POCKET_NAME, pocket_owner: user,
        currency_code: like.currency_code, currency_symbol: like.currency_symbol,
        time_zone: like.time_zone, month_start_day: like.month_start_day)
      household.memberships.create!(user: user, role: "owner")
      household.envelopes.create!(name: ENVELOPE_NAME, emoji: "👛", color: Envelope::COLORS.first, position: 1)
      household.envelopes.create!(name: "Piggy bank", kind: "piggy", color: Envelope::PIGGY_COLOR, position: 1000,
        goal_cents: 10_000, goal_name: "Something for me", goal_set_on: household.today)
      FUNDING_SOURCES.each { |name| household.funding_sources.create!(name: name) }
      household
    end
    private_class_method :create!
  end
end
