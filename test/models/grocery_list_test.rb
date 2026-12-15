require "test_helper"

class GroceryListTest < ActiveSupport::TestCase
  setup do
    @household = create_household(name: "Moyo family")
    @rudo = owner_of(@household)
  end

  test "the default envelope is the household's groceries envelope" do
    assert_equal env(@household, "Groceries"), GroceryList.default_envelope(@household)
    no_groceries = create_household(envelopes: [ "Transport", "Gas" ])
    assert_nil GroceryList.default_envelope(no_groceries)
  end

  test "a list's envelope must be one of the household's spendable envelopes" do
    other = create_household(name: "Other")
    list = @household.grocery_lists.new(name: "Groceries", created_by: @rudo, envelope: env(other, "Groceries"))
    assert_not list.valid?
    assert_includes list.errors[:envelope], "must be one of this household's envelopes"

    list.envelope = @household.piggy
    assert_not list.valid?
    assert_includes list.errors[:envelope], "can't be the piggy bank"

    list.envelope = nil
    assert list.valid?, "an envelope can be picked later"
  end

  test "names are squished and capped" do
    list = @household.grocery_lists.create!(name: "  Month-end   bulk shop ", created_by: @rudo)
    assert_equal "Month-end bulk shop", list.name
    assert_not @household.grocery_lists.new(name: "x" * 61, created_by: @rudo).valid?
    assert_not @household.grocery_lists.new(name: " ", created_by: @rudo).valid?
  end
end

class GroceryItemTest < ActiveSupport::TestCase
  setup do
    @household = create_household(name: "Moyo family")
    @rudo = owner_of(@household)
    @list = @household.grocery_lists.create!(name: "Groceries", created_by: @rudo)
  end

  def item(**attrs)
    @list.items.new({ household: @household, added_by: @rudo, name: "Bread" }.merge(attrs))
  end

  test "estimate is entered in currency units, stored in cents, and blank clears it" do
    i = item(estimate: "2.50")
    assert_equal 250, i.estimate_cents
    assert_equal "member", i.estimate_source
    i.estimate = ""
    assert_nil i.estimate_cents
    assert_nil i.estimate_source
    i.estimate = "abc"
    assert_not i.valid?
    assert_includes i.errors[:estimate], "must be an amount like 2.50"
  end

  test "aisle must be a known aisle and the list must be the household's" do
    assert_not item(aisle: "garden").valid?
    other = create_household(name: "Other")
    other_list = other.grocery_lists.create!(name: "Theirs", created_by: owner_of(other))
    i = GroceryItem.new(household: @household, grocery_list: other_list, added_by: @rudo, name: "Bread")
    assert_not i.valid?
    assert_includes i.errors[:grocery_list], "must be one of this household's lists"
  end

  test "negative estimates are refused by the model and the database" do
    assert_not item(estimate_cents: -1).valid?
    i = item.tap(&:save!)
    assert_raises(ActiveRecord::StatementInvalid) { i.update_columns(estimate_cents: -5) }
  end
end

class GroceriesAislesTest < ActiveSupport::TestCase
  test "suggests an aisle from whole words, longest keyword first" do
    assert_equal "produce", Groceries::Aisles.suggest("Tomatoes")
    assert_equal "pantry", Groceries::Aisles.suggest("Tomato sauce")
    assert_equal "pantry", Groceries::Aisles.suggest("Peanut butter")
    assert_equal "dairy", Groceries::Aisles.suggest("2 litres milk")
    assert_equal "meat", Groceries::Aisles.suggest("Chicken pieces")
    assert_equal "household", Groceries::Aisles.suggest("Washing powder")
    assert_equal "care", Groceries::Aisles.suggest("Toothpaste")
    assert_equal "other", Groceries::Aisles.suggest("Birthday card")
    assert_equal "other", Groceries::Aisles.suggest("Spearmint gum"), "pear is not in spearmint"
  end

  test "the matcher needs every meaningful word of the item in the line" do
    assert Groceries::Matcher.match?("Bread", "BAKERS INN BREAD 700G")
    assert Groceries::Matcher.match?("Eggs", "Eggs 30 tray")
    assert Groceries::Matcher.match?("2 kg rice", "Rice 2kg")
    assert_not Groceries::Matcher.match?("Brown bread", "White bread")
    assert_not Groceries::Matcher.match?("2 kg", "Rice 2kg"), "units alone never match"
    assert_not Groceries::Matcher.match?("Milk", "Milky bar")
  end
end
