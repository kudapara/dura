require "application_system_test_case"

# A shared shopping list in two phone-sized browsers: Rudo adds and claims,
# Tafadzwa sees it live, Rudo ticks and finishes the shop, and the spend
# comes out of the Groceries envelope.
class GroceryListTest < ApplicationSystemTestCase
  setup do
    @household = create_household(user: create_user("Rudo"), name: "Moyo family")
    @rudo = owner_of(@household)
    @tafadzwa = create_user("Tafadzwa")
    @household.memberships.create!(user: @tafadzwa, role: "member")
    @groceries = env(@household, "Groceries")
    cash_in!(@household, { @groceries => 5_000 })
    @list = @household.grocery_lists.create!(name: "Groceries", envelope: @groceries, created_by: @rudo)
  end

  # Item buttons are named by their aria-label ("Tick Bread").
  def press(label) = find("button[aria-label=\"#{label}\"]").click

  test "add, claim, tick and finish the shop, live on a partner's phone" do
    using_session(:tafadzwa) do
      sign_in_through_ui @tafadzwa
      visit grocery_list_path(@list)
      assert_text "The list is empty"
    end

    sign_in_through_ui @rudo
    open_menu_item("#shopping-entry")
    assert_selector "h1", text: "Shopping lists"
    click_on "Open"
    assert_selector "h1", text: "Groceries"

    fill_in "Add something", with: "Fresh milk"
    assert_equal "dairy", find("#item_aisle").value, "the aisle is suggested while typing"
    fill_in "How many?", with: "2 litres"
    fill_in "Price estimate (optional)", with: "1.50"
    click_on "Add to the list"
    assert_selector ".shop-aisle[aria-label=Dairy] .gi", text: "Fresh milk"
    fill_in "Add something", with: "Bread"
    fill_in "Price estimate (optional)", with: "1.20"
    click_on "Add to the list"
    assert_selector ".shop-aisle[aria-label=Pantry] .gi", text: "Bread"
    assert_selector ".shop-summary .to-buy", text: "~$2.70"

    press "I'll get Fresh milk"
    assert_selector ".gi", text: /Fresh milk.*You're getting this/m

    using_session(:tafadzwa) do
      assert_selector ".gi", text: /Fresh milk.*Rudo is getting this/m
      assert_no_selector "button[aria-label='Unclaim Fresh milk']", visible: true
      assert_selector ".shop-summary .to-buy", text: "~$2.70"
    end

    press "Tick Fresh milk"
    press "Tick Bread"
    assert_selector ".trolley .gi", count: 2
    assert_selector ".shop-summary .to-buy", text: "~$0.00"
    using_session(:tafadzwa) { assert_selector ".trolley .gi", count: 2 }

    click_on "Finish the shop"
    within "#sheet" do
      assert_field "How much did you pay?", with: "2.7"
      fill_in "How much did you pay?", with: "2.90"
      click_on "Record the shop"
    end
    assert_no_selector "#sheet .grab"
    assert_text "The list is empty"
    using_session(:tafadzwa) { assert_text "The list is empty" }

    spend = @household.spends.order(:id).last
    assert_equal 290, spend.amount_cents
    assert_equal @groceries.id, spend.budget_envelope_id
    assert_equal 4_710, @groceries.reload.balance_cents
  end
end
