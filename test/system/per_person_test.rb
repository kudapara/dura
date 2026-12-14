require "application_system_test_case"

# Filtering by member in a phone-sized browser: the Bills page chips narrow the
# due dates and the figures to one person, the choice is remembered, and the
# table's chips show only that person's envelopes with their totals.
class PerPersonSystemTest < ApplicationSystemTestCase
  setup do
    travel_to Time.zone.local(2026, 12, 2, 12)
    @alex = create_user("Alex")
    @household = create_household(user: @alex, name: "Moyo family")
    @sam = create_user("Sam")
    @household.memberships.create!(user: @sam, role: "member")
    @groceries = env(@household, "Groceries")
    cash_in!(@household, { @groceries => 50_000, env(@household, "Transport") => 10_000 })
    @groceries.update!(owner: @sam)
    [ [ "Rent", 10_000, nil ], [ "Phone", 6_000, { split: "equal", user_ids: [ @sam.id ] } ] ].each do |name, cents, who|
      Bills::Create.call(household: @household, user: @alex, responsibility: who,
        attributes: { name: name, amount_cents: cents, due_on: Date.new(2026, 12, 20), repeat: "monthly", envelope_id: @groceries.id })
    end
  end

  teardown { travel_back }

  test "filter bills and envelopes by member" do
    sign_in_through_ui @alex
    visit bills_path
    assert_selector ".bill-row", text: "Rent"
    assert_selector ".bill-row", text: "Phone"

    within(".member-chips") { click_on "Mine" }
    assert_selector ".member-chips .chip.on", text: "Mine"
    assert_selector ".bill-row", text: "Rent"
    assert_no_selector ".bill-row", text: "Phone"
    assert_selector ".bill-totals .stat", text: /Your share\s*\$50\.00/i

    within(".member-chips") { click_on "Sam" }
    assert_selector ".bill-row", text: "Phone"
    assert_selector ".bill-totals .stat", text: /Sam's share\s*\$110\.00/i

    # Pay Sam's phone bill as Alex: it shows as paid by Alex.
    # The page also shows next month's due dates: pay the first one.
    within(first(".bill-row", text: "Phone")) { click_on "Pay" }
    within("#sheet") { click_on "Pay it" }
    assert_selector ".bill-row .paid-avatars", text: "Alex"
    assert_selector ".member-legend", text: /Alex \$60\.00/

    visit root_path
    within(".member-chips") { click_on "Sam" }
    assert_selector "section.tbl .slot", count: 1
    assert_selector "section.tbl .slot .keeper .avatar", text: "S"
    assert_selector ".member-totals", text: /Cash \$440\.00/

    visit bills_path
    assert_selector ".member-chips .chip.on", text: "Sam" # remembered
    within(".member-chips") { click_on "All" }
    assert_selector ".bill-row", text: "Rent"
  end
end
