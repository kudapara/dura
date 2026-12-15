require "test_helper"

# The month page: four figures (exchange cost lives here now, not on the
# table), each envelope against its budget, the plan, and links to the recap.
class MonthPageTest < ActionDispatch::IntegrationTest
  setup do
    @household = create_household(name: "Kuda & family")
    @groceries = env(@household, "Groceries")
    @groceries.update!(monthly_budget_cents: 5_000)
    cash_in!(@household, { @groceries => 8_000 })
    spend!(@household, @groceries, 6_000)
    sign_in_with_household(owner_of(@household), @household)
  end

  test "this month shows the figures, an over-budget envelope and the recap links" do
    get month_summary_path
    assert_response :success
    assert_select ".month-head .eyebrow", "This month, so far"
    assert_select ".month-figs dt", text: "Exchange cost"
    assert_select ".month-figs dd", text: "$60.00"
    assert_select "table.summary th[scope=row]", text: /Groceries/
    assert_select "table.summary td.over", text: "#{Money::MINUS}$10.00"
    assert_select "table.summary .meter.over"
    assert_select "a.month-link[href=?]", recap_path(month: Time.current.in_time_zone(@household.zone).strftime("%Y-%m"))
  end

  test "an earlier month is not 'so far' and can step forward" do
    get month_summary_path(month: "2026-01")
    assert_response :success
    assert_select ".month-head .eyebrow", "Month"
    assert_select ".pager a[aria-label^='Next month']"
  end
end
