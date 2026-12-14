require "application_system_test_case"

# Who's put in, in a phone-sized browser: Rudo feeds the piggy for Tendai,
# then the piggy's sheet lists each person and splits the bar by colour.
class GoalContributionsTest < ApplicationSystemTestCase
  setup do
    @household = create_household(user: create_user("Rudo"), name: "Moyo family", goal_cents: 100_000)
    @rudo = owner_of(@household)
    @tendai = create_user("Tendai")
    @household.memberships.create!(user: @tendai, role: "member")
    @groceries = env(@household, "Groceries")
    cash_in!(@household, { @groceries => 50_000 })
    Ledger::MoveCash.call(household: @household, user: @rudo, from_id: @groceries.id, to_id: @household.piggy.id, amount_cents: 15_000)
  end

  test "feed the piggy for your partner and see who's put in" do
    sign_in_through_ui @rudo
    find("#piggy_card").click
    within("#sheet") { click_on "Feed it" }
    within "#sheet" do
      select "Groceries", from: "From"
      fill_in "Amount", with: "25"
      select "Tendai", from: "Put in by"
      click_on "Drop it in"
    end
    assert_no_selector "#sheet form"

    find("#piggy_card").click
    within "#sheet" do
      assert_text(/Who's put in/i)
      assert_selector ".goal-who li", text: /Rudo\s+\$150\.00/
      assert_selector ".goal-who li", text: /Tendai\s+\$25\.00/
      assert_selector ".goalbar.split i", count: 2
      assert_selector ".goalbar.split[aria-label='17% saved: Rudo $150.00, Tendai $25.00']"
      assert_text "$825.00 still to save"
    end
  end
end
