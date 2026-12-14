# Builders for ledger tests. Households are created through the real
# onboarding service so every test exercises the same setup users get.
module LedgerTestHelper
  PRESETS = [ "Groceries", "Transport", "Gas", "Airtime & data" ].freeze

  # People made here have given the core consent (consent: false for someone
  # who hasn't yet, e.g. an existing user before K-4). AI stays off unless
  # ai: true, as in the app.
  def create_user(name = "Kuda", email: nil, consent: true, ai: false)
    user = User.create!(first_name: name, email_address: email || "#{name.downcase}-#{SecureRandom.hex(4)}@example.test",
      password: "password123")
    give_consent!(user, ai: ai) if consent
    user
  end

  # Writes consent rows directly (no copy email), as Consents::Grant would.
  def give_consent!(user, ai: false)
    kinds = [ "core", ("ai" if ai) ].compact
    kinds.each do |kind|
      next if Consent.active?(user, kind)
      user.consents.create!(kind: kind, version: Consent::VERSION, granted_at: Time.current, copy_via: "email")
    end
    user
  end

  def give_ai_consent!(user) = give_consent!(user, ai: true)

  def create_household(user: create_user, name: "Test family", envelopes: PRESETS, goal_cents: 40_000)
    Households::Setup.call(user: user, name: name, envelope_names: envelopes, goal_name: "Emergency fund", goal_cents: goal_cents)
  end

  def env(household, name)
    household.envelopes.find_by!(name: name)
  end

  def owner_of(household)
    household.memberships.owners.first.user
  end

  def cash_in!(household, splits, electronic: nil, user: owner_of(household))
    cash = splits.values.sum
    Ledger::RecordCashIn.call(household: household, user: user,
      funding_source_id: household.funding_sources.first.id, electronic_cents: electronic || cash,
      cash_cents: cash, splits: splits.transform_keys { |k| k.is_a?(Envelope) ? k.id : k })
  end

  def spend!(household, budget, amount, cash: budget, user: owner_of(household), **opts)
    Ledger::RecordSpend.call(household: household, user: user, budget_envelope_id: budget.id,
      cash_envelope_id: cash.id, amount_cents: amount, **opts)
  end

  def balances(household)
    household.envelopes.reload.order(:id).to_h { |e| [ e.name, e.balance_cents ] }
  end

  # Cached balances must equal the sum of postings, and every entry must net
  # to zero in each of its currencies. Asserted after every mutation in the ledger tests.
  def assert_ledger_consistent(household)
    household.envelopes.reload.each do |e|
      computed = household.postings.where(account_type: "Envelope", account_id: e.id.to_s).sum(:amount_cents)
      assert_equal computed, e.balance_cents, "cached balance drifted for #{e.name}"
    end
    unbalanced = household.postings.group(:entry_id, :currency_code).having("SUM(amount_cents) <> 0").count
    assert_empty unbalanced, "unbalanced entries: #{unbalanced.keys}"
  end

  # Minitest 6 has no Object#stub; swap Coach.configured? for the block.
  def with_coach_configured(value)
    original = Coach.method(:configured?)
    Coach.define_singleton_method(:configured?) { value }
    yield
  ensure
    Coach.define_singleton_method(:configured?, original)
  end

  def sign_in_with_household(user, household)
    sign_in_as(user)
    post switch_household_path(household)
  end

  # N22: a loan's first payment is after the day it is asked for. For a loan
  # that is due (or behind) now, ask for it back then: travel to `time`, run
  # the block, come back to where the clock was (frozen or real).
  def back_then(time)
    frozen = simple_stubs.stubbed?
    now = Time.current
    travel_to(time)
    yield
  ensure
    frozen ? travel_to(now) : travel_back
  end
end
