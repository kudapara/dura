require "application_system_test_case"

# "What we buy" in a phone-sized browser: list what a spend bought from its
# sheet, see the items, mark one as a nice-to-have, and add what is due to a
# shopping list.
class WhatWeBuyTest < ApplicationSystemTestCase
  setup do
    travel_to Time.zone.local(2026, 12, 18, 12)
    @household = create_household(user: create_user("Kuda"), name: "Paradzayi family")
    @kuda = owner_of(@household)
    @groceries = env(@household, "Groceries")
    cash_in!(@household, { @groceries => 200_000 })
    @today = @household.today
    products = Catalogue::Products.new(@household)
    [ 21, 14, 7 ].each do |days_ago|
      on = @today - days_ago
      entry = spend!(@household, @groceries, 120, occurred_at: @household.zone.local(on.year, on.month, on.day, 12))
      PurchaseLine.create!(household: @household, product: products.for("Bread"), entry: entry, source: "receipt", name: "Bread",
        merchant: "OK Mart", purchased_on: on, amount_cents: 120, currency_code: @household.currency_code)
    end
    @market = spend!(@household, @groceries, 1_000, note: "Market")
  end

  teardown { travel_back }

  test "list a spend's items, tag one, and add what is due to a shopping list" do
    sign_in_through_ui @kuda
    visit entry_path(@market)
    click_on "List what this was"
    fill_in "Items", with: "chocolate 2.50\ntomatoes"
    click_on "Save the items"
    assert_selector ".flash", text: "Listed 2 items on that spend."

    navigate_to :money, :buying
    assert_selector "#products tbody tr", count: 3
    assert_selector "#coverage b", text: "100%"
    click_on "Chocolate"
    assert_selector "#necessity-note", text: "Dura's guess"
    find("label", text: "Need", exact_text: true).click
    assert_selector "#necessity-note", text: "You chose this"
    assert_equal "need", @household.products.find_by!(name: "Chocolate").necessity

    visit due_products_path
    assert_selector "#due-items li", count: 1
    assert_selector "#due-total", text: "$1.20"
    click_on "Add the ticked ones to a shopping list"
    assert_selector ".flash", text: "Added 1 item to Groceries."
    assert_equal [ "Bread" ], @household.grocery_lists.sole.items.pluck(:name)
  end
end
