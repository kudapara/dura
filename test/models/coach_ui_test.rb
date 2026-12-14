require "test_helper"

# PRD §8.7 rich answers: the model picks a component from a fixed set and
# points at a tool result; every value shown comes from the server.
class CoachUiTest < ActiveSupport::TestCase
  setup do
    @household = create_household
    @user = owner_of(@household)
    @groceries = env(@household, "Groceries")
    cash_in!(@household, { @groceries => 5_000, env(@household, "Transport") => 2_000 })
    spend!(@household, @groceries, 1_250, note: "Bread")
    @turn = Coach::Turn.new(@household, @user)
    @tools = Coach::Tools.for(@household, user: @user, turn: @turn).index_by(&:name)
  end

  def show(**args) = @tools["show"].call(**args)

  test "read tool results get a ref and keep exact cents server side" do
    result = @tools["affordability"].call(amount: 10, envelope: "Groceries")
    assert_equal "r1", result[:ref]
    assert_equal 37.5, result[:cash_in_envelope]
    assert_equal 3_750, @turn.result("r1")[:data][:cash_in_envelope].cents
    assert_includes result.to_json, "\"cash_in_envelope\":37.5", "the model still sees a plain number"
  end

  test "figure: the value is read from the tool result, not from the model" do
    ref = @tools["affordability"].call(amount: 10, envelope: "Groceries")[:ref]
    assert_equal({ shown: "figure" }, show(component: "figure", source: ref, field: "cash_in_envelope", title: "Cash left"))
    block = @turn.blocks.last
    assert_equal [ "figure", "money", 3_750, "Cash left" ], block.values_at("type", "kind", "value", "title")
  end

  test "titles with digits are not trusted: the default title is used" do
    ref = @tools["affordability"].call(amount: 10, envelope: "Groceries")[:ref]
    show(component: "figure", source: ref, field: "cash_in_envelope", title: "You have $9,999.00")
    assert_not_includes @turn.blocks.last["title"], "9"
  end

  test "unknown components, missing refs and non-numeric fields are refused with a reason" do
    ref = @tools["affordability"].call(amount: 10, envelope: "Groceries")[:ref]
    assert_match "Unknown component", show(component: "pie3d", source: ref)[:error]
    assert_match "no tool result", show(component: "figure", source: "r99", field: "amount")[:error]
    assert_match "isn't a number", show(component: "figure", source: ref, field: "envelope")[:error]
    assert_match "needs bills_due", show(component: "bills_due", source: ref)[:error]
    assert_empty @turn.blocks
  end

  test "breakdown and bar chart rows come from the result's list" do
    ref = @tools["spending_by_envelope"].call[:ref]
    show(component: "breakdown", source: ref)
    show(component: "bar_chart", source: ref)
    breakdown, bars = @turn.blocks
    row = breakdown["rows"].find { it["label"] == "Groceries" }
    assert_equal 1_250, row["cents"]
    assert_equal @groceries.monthly_budget_cents, row["of_cents"]
    assert_equal breakdown["rows"], bars["rows"]
    assert Coach::Ui.component_for(bars)
  end

  test "envelope card reads the live envelope; progress reads a goal" do
    show(component: "envelope_card", envelope: "groceries")
    card = @turn.blocks.last
    assert_equal [ "Groceries", 3_750, 1_250 ], card.values_at("title", "balance_cents", "spent_cents")

    ref = @tools["piggy_projection"].call[:ref]
    show(component: "progress", source: ref)
    assert_equal 40_000, @turn.blocks.last["of_cents"]
  end

  test "bills due lists unpaid bills from the bills_due result" do
    @household.bills.create!(name: "Rent", amount_cents: 30_000, envelope: @groceries, due_on: @household.today + 3, repeat: "monthly", created_by: @user)
    ref = @tools["bills_due"].call[:ref]
    show(component: "bills_due", source: ref)
    rows = @turn.blocks.last["rows"]
    assert_equal [ "Rent", 30_000 ], rows.first.values_at("label", "cents")
  end

  test "at most four blocks per answer" do
    5.times { show(component: "envelope_card", envelope: "Groceries") }
    assert_equal Coach::Turn::MAX_BLOCKS, @turn.blocks.size
  end

  test "stored blocks are checked again when rendered; bad ones fall back to text" do
    assert_nil Coach::Ui.component_for({ "type" => "iframe", "text" => "hi" })
    assert_nil Coach::Ui.component_for({ "type" => "figure", "kind" => "money", "title" => "x", "value" => "lots", "text" => "x" })
    assert_nil Coach::Ui.component_for("not a hash")
    assert_nil Coach::Ui.component_for({ "type" => "envelope_card", "title" => "x", "balance_cents" => 1, "color" => "red;background:url(x)" })
    assert_equal "hi", Coach::Ui.fallback_text({ "type" => "iframe", "text" => "hi" })
    assert_nil Coach::Ui.fallback_text({ "type" => "iframe", "text" => { "html" => "<b>" } })
  end

  test "the message partial renders valid blocks, escapes text and degrades unknown ones" do
    message = CoachMessage.create!(household: @household, user: @user, role: "assistant", content: "Here.", blocks: [
      { "type" => "figure", "kind" => "money", "title" => "Cash <script>", "value" => 3_750, "text" => "Cash: $37.50" },
      { "type" => "hologram", "text" => "Plain fallback <b>" },
      { "type" => "breakdown", "title" => "Broken", "rows" => "nope", "text" => "Broken list" }
    ])
    html = ApplicationController.render(partial: "coaches/message", locals: { message: message })
    assert_includes html, "$37.50"
    assert_includes html, "Cash &lt;script&gt;"
    assert_includes html, "Plain fallback &lt;b&gt;"
    assert_includes html, "Broken list"
    assert_not_includes html, "<script>"
    assert_equal 1, html.scan("ui-block ui-figure").size
  end

  test "show is only offered in a chat with a person" do
    assert_nil Coach::Tools.for(@household).find { it.name == "show" }
  end

  test "shopping_list: built from the shopping_lists result, one list at a time, and checked again at render" do
    list = @household.grocery_lists.create!(name: "Groceries", envelope: @groceries, created_by: @user)
    Groceries::AddItem.call(list: list, user: @user, name: "Milk", quantity: "2 litres", estimate: "1.10")
    ticked = Groceries::AddItem.call(list: list, user: @user, name: "Bread")
    Groceries::Tick.call(item: ticked, user: @user)
    ref = @tools["shopping_lists"].call[:ref]
    assert_equal({ shown: "shopping_list" }, show(component: "shopping_list", source: ref))
    block = @turn.blocks.last
    assert_equal [ "Groceries", 110 ], block.values_at("title", "total_cents")
    assert_equal [ { "label" => "Milk, 2 litres", "cents" => 110 }, { "label" => "Bread", "state" => "ticked" } ], block["rows"]
    assert Coach::Ui.component_for(block)
    assert_nil Coach::Ui.component_for(block.merge("rows" => [ { "label" => "Milk", "state" => "stolen" } ]))

    @household.grocery_lists.create!(name: "Bulk", created_by: @user)
    ref = @tools["shopping_lists"].call[:ref]
    assert_match "Name the list", show(component: "shopping_list", source: ref)[:error]
    assert_equal({ shown: "shopping_list" }, show(component: "shopping_list", source: ref, list: "groceries"))
    other = @tools["affordability"].call(amount: 1, envelope: "Groceries")[:ref]
    assert_match "needs shopping_lists", show(component: "shopping_list", source: other)[:error]
  end
end
