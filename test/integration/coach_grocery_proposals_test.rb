require "test_helper"
require_relative "../test_helpers/fake_coach_llm"

# The coach and the shopping list, end to end with the model stubbed: it can
# read the open lists, show one, and draft items that only the asker's
# Confirm puts on the list, once.
class CoachGroceryProposalsTest < ActionDispatch::IntegrationTest
  include FakeCoachLlm

  TURBO = { "Accept" => "text/vnd.turbo-stream.html" }.freeze

  setup do
    @household = create_household
    @user = give_ai_consent!(owner_of(@household))
    @groceries = env(@household, "Groceries")
    cash_in!(@household, { @groceries => 5_000 })
    @list = @household.grocery_lists.create!(name: "Groceries", envelope: @groceries, created_by: @user)
    Groceries::AddItem.call(list: @list, user: @user, name: "Onions", quantity: "3", estimate: "1.50")
    sign_in_as @user
    Rails.cache.clear
  end

  BOLOGNESE = lambda do |tools, _question|
    ref = tools["shopping_lists"].call[:ref]
    tools["show"].call(component: "shopping_list", source: ref)
    result = tools["propose_add_grocery_items"].call(items: "Mince: 500 g; Spaghetti: 500 g; Onions: 2; Tinned tomatoes: 2 tins")
    "I've drafted the bolognese shopping. #{result[:note]}"
  end

  def ask(text, script = BOLOGNESE)
    with_fake_llm(script) do
      perform_enqueued_jobs do
        post coach_messages_path, headers: TURBO, params: { message: { content: text } }
      end
    end
    assert_response :success
  end

  def proposal = CoachProposal.last

  test "ask for a dish, see the list block and the card, confirm, and the items are added once" do
    ask("add what I need for spaghetti bolognese for 4")
    reply = CoachMessage.where(role: "assistant").last
    assert_equal "done", reply.status
    assert_includes reply.content, "Left off because they are already on Groceries: Onions"
    assert_equal [ "shopping_list" ], reply.blocks.map { it["type"] }
    assert proposal.pending?
    assert_equal 1, @list.items.count, "nothing is added before Confirm"

    get coach_path
    assert_select ".ui-shopping" do
      assert_select ".ui-title", text: "Groceries"
      assert_select "li", text: /Onions, 3/
      assert_select "b", text: "~$1.50"
    end
    assert_select "#coach_proposal_#{proposal.id}" do
      assert_select ".pill", text: "Needs your OK"
      assert_select "li > span", text: "Add Mince, Spaghetti, and Tinned tomatoes to Groceries"
      assert_select ".small", text: "Mince, 500 g · Meat"
      assert_select ".small", text: "Spaghetti, 500 g · Pantry"
      assert_select ".small", text: "Already on your list, so left off: Onions."
      assert_select "button", text: "Confirm"
    end

    post confirm_coach_proposal_path(proposal), headers: TURBO
    assert_response :success
    assert_includes response.body, "Added 3 items to Groceries."
    assert_includes response.body, grocery_list_path(@list)
    post confirm_coach_proposal_path(proposal), headers: TURBO
    assert_equal 4, @list.items.count, "a double tap adds once"
    assert_equal 1, @list.items.where(name: "Onions").count

    get grocery_list_path(@list)
    assert_select "body", text: /Tinned tomatoes/
  end

  test "with several lists and no name, the coach is told to ask and no card is drafted" do
    @household.grocery_lists.create!(name: "Month-end bulk", created_by: @user)
    answer = nil
    ask("add milk to the shopping list", ->(tools, _q) {
      answer = tools["propose_add_grocery_items"].call(items: "Milk")
      "Which list?"
    })
    assert_match "Ask which one", answer[:error]
    assert_nil proposal
  end

  test "the read tool: items, claimed and ticked, the estimate and the envelope, never who" do
    partner = create_user("Rudo")
    @household.memberships.create!(user: partner, role: "member")
    bread = Groceries::AddItem.call(list: @list, user: partner, name: "Bread", estimate: "1.20")
    Groceries::Claim.call(item: bread, user: partner)
    milk = Groceries::AddItem.call(list: @list, user: @user, name: "Milk")
    Groceries::Tick.call(item: milk, user: @user)

    turn = Coach::Turn.new(@household, @user)
    result = Coach::Tools.for(@household, user: @user, turn: turn).index_by(&:name)["shopping_lists"].call
    list = result[:lists].sole
    assert_equal "Groceries", list[:name]
    assert_equal [ "Onions", "Bread", "Milk" ], list[:items].map { it[:name] }
    assert_equal({ name: "Bread", aisle: "Pantry", estimate: 1.2, claimed: true, ticked: false }, list[:items][1])
    assert list[:items][2][:ticked]
    assert_equal 270, list[:still_to_buy].cents, "ticked items are not still to buy"
    assert_equal "Groceries", list[:envelope][:name]
    assert_equal 5_000, list[:envelope][:cash_left].cents
    assert_equal Groceries::Summary.new(@list).budget_left_cents, list[:envelope][:budget_left]&.cents
    assert_not_includes result.to_json, "Rudo", "who claimed it is not sent"
    assert_nil list[:estimates_currency], "one currency: rows look as they always did"

    assert_match "no shopping list called", Coach::Tools.for(@household, user: @user, turn: turn).index_by(&:name)["shopping_lists"].call(list: "Hardware")[:error]
    assert_not_includes Coach::Tools.for(@household).map(&:name), "shopping_lists", "the weekly check-in doesn't read lists"
  end

  test "multi-currency: estimates are in the household currency, the envelope's figures in its own" do
    rand = @household.envelopes.create!(name: "Rand", currency_code: "ZAR")
    @list.update!(envelope: rand)
    turn = Coach::Turn.new(@household, @user)
    list = Coach::Tools.for(@household, user: @user, turn: turn).index_by(&:name)["shopping_lists"].call[:lists].sole
    assert_equal "USD", list[:estimates_currency]
    assert_equal "ZAR", list[:envelope][:currency]
    assert_equal false, list[:estimate_over_cash], "never compared across currencies"
  end

  test "a partner in the same household can't confirm my grocery card" do
    ask("add what I need for spaghetti bolognese for 4")
    partner = create_user("Rudo")
    @household.memberships.create!(user: partner, role: "member")
    sign_in_as partner
    post confirm_coach_proposal_path(proposal), headers: TURBO
    assert_response :not_found
    assert_equal 1, @list.items.count
  end
end
