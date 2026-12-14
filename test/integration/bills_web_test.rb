require "test_helper"

# The Bills page groups every open due date so nothing vanishes (audit IA-5),
# and paying more than the envelope holds warns first (audit BILL-1).
class BillsWebTest < ActionDispatch::IntegrationTest
  setup do
    travel_to Time.zone.local(2026, 12, 14, 12)
    @household = create_household(user: create_user("Rudo"), name: "Moyo family")
    @rudo = owner_of(@household)
    @groceries = env(@household, "Groceries")
    cash_in!(@household, { @groceries => 8_950 })
    sign_in_with_household(@rudo, @household)
  end

  teardown { travel_back }

  def bill!(name, due_on, cents = 10_000)
    @household.bills.create!(name: name, amount_cents: cents, due_on: due_on, repeat: "none", envelope: @groceries, created_by: @rudo)
  end

  test "overdue, this week, later this month, next month: each bill in its group" do
    bill!("Water", Date.new(2026, 12, 10))
    bill!("DStv", Date.new(2026, 12, 18))
    bill!("Rent", Date.new(2026, 12, 28))
    bill!("School fees", Date.new(2027, 1, 3))

    get bills_path
    assert_response :success
    assert_select "#bills-overdue .bill-row", text: /Water/
    assert_select "#bills-overdue .count-pill", "1"
    assert_select "#bills-this-week .bill-row", text: /DStv/
    assert_select "#bills-later .bill-row", text: /Rent/
    assert_select "#bills-next-month .bill-row", text: /School fees/
    assert_select ".bill-totals .stat", text: /This month\s*\$300/
  end

  test "a bill first due next month shows straight after it is added" do
    post bills_path, params: { bill: { name: "School fees", amount: "450", due_on: "2027-01-03", repeat: "none", envelope_id: @groceries.id } }
    assert_redirected_to bills_path
    follow_redirect!
    assert_select ".flash", text: /Added School fees\. First due 3 Jan/
    assert_select "#bills-next-month .bill-row", text: /School fees/
  end

  test "paying more than the envelope holds asks first, without JavaScript too" do
    rent = bill!("Rent", Date.new(2026, 12, 15), 45_000)
    occurrence = rent.occurrences.first || (get(bills_path) && rent.occurrences.reload.first)

    get pay_bill_occurrence_path(rent, occurrence)
    assert_select "#bill-pay-form[data-overdraw-balance-value='8950']"

    post record_payment_bill_occurrence_path(rent, occurrence), params: { amount: "450" }
    assert_response :unprocessable_entity
    assert_select "#overdraw-warning:not([hidden])", text: /Groceries only holds \$89\.50\. This is \$360\.50 more\./
    assert_select "input[name=overdraw][value='1']"
    assert_select "button[type=submit]", "Pay anyway"
    assert_equal 8_950, @groceries.reload.balance_cents, "nothing moved"

    post record_payment_bill_occurrence_path(rent, occurrence), params: { amount: "450", overdraw: "1" }
    assert_redirected_to bills_path
    assert_equal(-36_050, @groceries.reload.balance_cents)
  end

  test "within what the envelope holds, it pays with no question" do
    rent = bill!("Rent", Date.new(2026, 12, 15), 5_000)
    get bills_path
    occurrence = rent.occurrences.reload.first
    post record_payment_bill_occurrence_path(rent, occurrence), params: { amount: "50" }
    assert_redirected_to bills_path
    assert_equal 3_950, @groceries.reload.balance_cents
  end

  test "the bill page leads with one Pay and keeps the rest in a menu" do
    rent = bill!("Rent", Date.new(2026, 12, 15), 5_000)
    get bill_path(rent)
    assert_select "a#pay-next.btn.pri", text: /Pay \$50\.00 due 15 Dec/
    assert_select ".bill-row details.more-menu", text: /Match a spend already recorded/
    assert_select ".bill-row details.more-menu button", text: /Skip this one/
  end
end

# The bill page with money on it: a due date's payment renders in the paid-by
# list. It used to call Entry#summary, which does not exist, so the page 500'd
# as soon as a due date was paid.
class BillPagePaymentsWebTest < ActionDispatch::IntegrationTest
  setup do
    travel_to Time.zone.local(2026, 12, 11, 10)
    @household = create_household(name: "Moyo family")
    @kuda = owner_of(@household)
    @groceries = env(@household, "Groceries")
    cash_in!(@household, { @groceries => 100_000 })
    @rent = @household.bills.create!(name: "Rent", amount_cents: 30_000, due_on: Date.new(2026, 12, 5),
      repeat: "monthly", envelope: @groceries, created_by: @kuda)
  end

  teardown { travel_back }

  test "a paid due date shows its payment on the bill page" do
    Bills::Occurrences.ensure_for(@household, from: Date.new(2026, 12, 5), to: Date.new(2026, 12, 5))
    occurrence = @rent.occurrences.find_by!(due_on: Date.new(2026, 12, 5))
    entry = Bills::Pay.call(household: @household, user: @kuda, occurrence_id: occurrence.id, note: "December rent")

    sign_in_as @kuda
    get bill_path(@rent)
    assert_response :success
    assert_select ".paid-by li", text: /#{Regexp.escape(@household.format_money(30_000))} by/
    assert_select ".paid-by a[href='#{entry_path(entry)}']", text: "December rent"
  end
end
