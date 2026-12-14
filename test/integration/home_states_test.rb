require "test_helper"

# The table in its states: brand new, everyday, over budget, empty and short
# envelopes, long names and big amounts.
class HomeStatesTest < ActionDispatch::IntegrationTest
  setup do
    @household = create_household
    @user = owner_of(@household)
    @groceries, @transport = env(@household, "Groceries"), env(@household, "Transport")
    sign_in_as @user
  end

  test "a brand-new household: no activity, the checklist as one row, no welcome over a used table" do
    get root_path
    assert_select ".recent-empty"
    assert_select "#tour details.tour-mini:not([open]) summary .tour-ring"
    assert_select ".env-card[data-state=empty]", minimum: 1
    assert_select ".env-card[data-state=empty] .cap", text: /\AEmpty/
    get entries_path
    assert_select ".empty h2", "No activity yet"
  end

  test "the hero reads like the direction: household, cash on hand, the month's cash in" do
    cash_in!(@household, { @groceries => 12_000, @transport => 6_000 })
    get root_path
    assert_select "#table_header .hh", "Test family"
    assert_select "#table_header .onhand .whole", "$180"
    assert_select "#table_header .onhand .cents", ".00"
    assert_select "#table_header .sub b", "+$180.00"
  end

  test "over budget and short envelopes say so in words, with a true minus" do
    @groceries.update!(monthly_budget_cents: 1_000)
    cash_in!(@household, { @groceries => 1_000 })
    spend!(@household, @groceries, 1_500)
    get root_path
    card = "##{ActionView::RecordIdentifier.dom_id(@groceries, :card)}"
    assert_select "#{card}[data-state=short] .bal.neg", "−$5.00"
    assert_select "#{card} .cap", "$5.00 over budget"
  end

  test "long names and seven-figure amounts keep the card's shape" do
    @groceries.update!(name: "Children's school fees and uniforms 2027")
    cash_in!(@household, { @groceries => 123_456_789 })
    get root_path
    card = "##{ActionView::RecordIdentifier.dom_id(@groceries, :card)}"
    assert_select "#{card} .bal[data-len=long]", "$1,234,567.89"
    assert_select "#{card} .label", "Children's school fees and uniforms 2027"
  end

  test "IOU rows name both envelopes in their actions" do
    cash_in!(@household, { @transport => 2_000 })
    spend!(@household, @groceries, 900, cash: @transport)
    get root_path
    assert_select "#ious .nrow a[aria-label=?]", "Square up the $9.00 Groceries owes Transport"
    assert_select "#ious .nrow a[aria-label=?]", "Forgive the $9.00 Groceries owes Transport"
  end

  test "stamps live on their own page" do
    get stamps_path
    assert_response :success
    assert_select ".stamp-row", Gamification::Stamps::ALL.size
    assert_select ".stamp-when.todo", Gamification::Stamps::ALL.size
  end

  test "the piggy page lists what went in and out of it" do
    household = create_household(name: "Saver home")
    sign_in_with_household(owner_of(household), household)
    get piggy_path
    assert_select ".elist", 0
    assert_select ".note", text: /Nothing saved yet/

    cash_in!(household, { household.piggy => 2_500 })
    get piggy_path
    assert_select ".elist .day-h", text: /Today/
    assert_select ".elist a.erow .amt", text: "+$25.00"
  end
end
