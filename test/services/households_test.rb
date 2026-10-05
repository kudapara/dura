require "test_helper"

class HouseholdsServicesTest < ActiveSupport::TestCase
  test "the demo household is flagged, consistent and has activity" do
    user = create_user
    demo = Households::DemoBuilder.call(user: user)

    assert demo.demo?
    assert demo.entries.count >= 10
    assert_ledger_consistent demo
    assert Ious::Calculator.new(demo).call.any?, "demo shows an IOU"
  end

  test "demo households can't be joined by code" do
    demo = Households::DemoBuilder.call(user: create_user)
    code = demo.regenerate_join_code!
    assert_nil Household.real.find_by_active_join_code(code)
  end

  test "export includes every live and undone entry with postings" do
    household = create_household
    groceries = env(household, "Groceries")
    entry = cash_in!(household, { groceries => 1_000 })
    Ledger::Reverse.call(household: household, user: owner_of(household), entry_id: entry.id)

    data = JSON.parse(Households::Export.new(household).to_json)
    assert_equal 2, data["entries"].size
    csv = CSV.parse(Households::Export.new(household).to_csv, headers: true)
    assert_equal 0, csv.sum { Money.parse(it["amount"]) }
  end
end
