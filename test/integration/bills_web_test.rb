require "test_helper"

# The bill page with money on it: a due date's payment renders in the paid-by
# list. It used to call Entry#summary, which does not exist, so the page 500'd
# as soon as a due date was paid.
class BillsWebTest < ActionDispatch::IntegrationTest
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
