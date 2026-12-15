require "test_helper"

class HouseholdTest < ActiveSupport::TestCase
  test "setup creates presets, exactly one piggy, funding sources and an owner" do
    user = create_user
    household = create_household(user: user)

    assert_equal LedgerTestHelper::PRESETS.sort, household.envelopes.spendable.pluck(:name).sort
    assert_equal 1, household.envelopes.where(kind: "piggy").count
    assert_equal 40_000, household.piggy.goal_cents
    assert_equal FundingSource::DEFAULTS.sort, household.funding_sources.pluck(:name).sort
    assert household.owner?(user)
  end

  test "month range honours month_start_day in the household time zone" do
    household = create_household
    household.update!(month_start_day: 25, time_zone: "Africa/Harare")

    range = household.month_range(Time.utc(2026, 10, 10, 12))
    assert_equal Time.find_zone("Africa/Harare").local(2026, 9, 25), range.begin
    assert_equal Time.find_zone("Africa/Harare").local(2026, 10, 25), range.end

    range = household.month_range(Time.utc(2026, 10, 26, 12))
    assert_equal Time.find_zone("Africa/Harare").local(2026, 10, 25), range.begin
  end

  test "join codes are 6 characters, unambiguous and expire" do
    household = create_household
    code = household.regenerate_join_code!

    assert_match(/\A[#{Household::JOIN_CODE_ALPHABET.join}]{6}\z/, code)
    assert_equal household, Household.find_by_active_join_code(code.downcase)

    travel 25.hours do
      assert_nil Household.find_by_active_join_code(code)
    end
  end

  test "month_start_day is limited to 1..28" do
    household = create_household
    household.month_start_day = 29
    assert_not household.valid?
  end

  test "the home currency formats with the household's own symbol, others with the registry's" do
    household = create_household
    household.update!(currency_symbol: "US$")
    assert_equal Money::Currency.fetch("USD"), household.currency
    assert_equal "US$12.50", household.format_money(1250)
    assert_equal "US$12.50", household.format_money(1250, "USD")
    assert_equal "ZiG300.00", household.format_money(30_000, "ZWG")
    assert_equal Money.new(500, "ZAR"), household.money(500, "ZAR")
  end
end
