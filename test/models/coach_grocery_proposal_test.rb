require "test_helper"

# PRD §8.7 + shopping lists: the coach drafts items for the shared list, the
# server checks them against the list, and Confirm adds them once, through
# Groceries::AddItems (so through Groceries::AddItem), all or nothing.
class CoachGroceryProposalTest < ActiveSupport::TestCase
  include ActionCable::TestHelper

  setup do
    @household = create_household
    @user = owner_of(@household)
    @groceries = env(@household, "Groceries")
    cash_in!(@household, { @groceries => 5_000 })
    @list = @household.grocery_lists.create!(name: "Groceries", envelope: @groceries, created_by: @user)
    @other = create_household(name: "Theirs")
    @their_list = @other.grocery_lists.create!(name: "Groceries", created_by: owner_of(@other))
  end

  def draft(*lines, household: @household, user: @user)
    message = CoachMessage.create!(household: household, user: user, role: "assistant", content: "Here you go.")
    CoachProposal.create!(household: household, user: user, coach_message: message, lines: lines)
  end

  def from_tool(**args) = Coach::Proposals::AddGroceryItems.from_tool(args, household: @household, user: @user)
  def add(name, list: @list, **opts) = Groceries::AddItem.call(list: list, user: @user, name: name, **opts)

  def confirmed_scan!(lines)
    scan = @household.receipt_scans.create!(user: @user, source: "email", email_text: "x", status: "confirmed", confirmed_at: Time.current)
    lines.each_with_index { |(name, cents), i| scan.items.create!(name: name, amount_cents: cents, position: i) }
  end

  test "drafted from the model's words, with quantities, aisles and the list's own estimates, added on confirm" do
    confirmed_scan!([ [ "BAKERS INN BREAD", 120 ], [ "Bread loaf", 140 ] ])
    change = from_tool(items: "Milk; Bread; Rice: 2 kg")
    assert change.valid?, change.errors.full_messages.to_sentence
    assert_equal @list.id, change.list_id
    assert_equal [ { "name" => "Milk" }, { "name" => "Bread" }, { "name" => "Rice", "quantity" => "2 kg" } ], change.items
    assert_equal "Add Milk, Bread, and Rice to Groceries", change.summary
    detail = change.detail
    assert_equal "Milk · Dairy", detail[0]
    assert_equal "Bread · Pantry · ~$1.30 est.", detail[1]
    assert_equal "Rice, 2 kg · Pantry", detail[2]
    assert_match "About $1.30 estimated for 1 of 3 items", detail.last
    assert_equal 0, @list.items.count, "drafting adds nothing"

    entries = @household.entries.count
    proposal = draft(change.to_payload)
    assert_difference -> { @list.items.count }, 3 do
      proposal.confirm!
    end
    assert proposal.confirmed?, proposal.error
    assert_equal "Added 3 items to Groceries.", proposal.results.first["text"]
    assert_equal "/shopping/#{@list.id}", proposal.results.first["path"]
    rice = @list.items.find_by!(name: "Rice")
    assert_equal [ "2 kg", "pantry", @user ], [ rice.quantity, rice.aisle, rice.added_by ]
    bread = @list.items.find_by!(name: "Bread")
    assert_equal [ 130, "history" ], [ bread.estimate_cents, bread.estimate_source ]
    assert_equal entries, @household.entries.count, "a list is never money"
  end

  test "commas work too, and the same item twice is kept once" do
    change = from_tool(items: "milk, bread, Milk")
    assert_equal %w[milk bread], change.items.map { it["name"] }
    assert_equal [ "Rice", "Eggs" ], from_tool(items: [ "Rice: 2 kg", "Eggs" ]).items.map { it["name"] }, "a list from the model works too"
  end

  test "items already on the open list are left off, and the card and the model are told" do
    add("Onion", quantity: "3")
    add("Salt")
    @list.items.find_by!(name: "Salt").update!(ticked_at: Time.current, ticked_by: @user)
    change = from_tool(items: "Mince: 500 g; Onions: 2; salt; Spaghetti; Tinned tomatoes: 2 tins")
    assert change.valid?
    assert_equal [ "Mince", "Spaghetti", "Tinned tomatoes" ], change.items.map { it["name"] }
    assert_equal [ "Onions", "salt" ], change.skipped
    assert_includes change.detail, "Already on your list, so left off: Onions and salt."
    assert_match "Onions and salt", change.tool_note

    assert_match "already on Groceries", from_tool(items: "Onions; Salt")
    # Bought (finished) items aren't on the open list any more.
    @list.items.update_all(done_at: Time.current)
    assert from_tool(items: "Onions").is_a?(Coach::Proposals::AddGroceryItems)
  end

  test "something added by a partner after the draft is left off at confirm, and if that is everything the card fails" do
    proposal = draft(from_tool(items: "Milk; Bread").to_payload)
    add("milk")
    proposal.confirm!
    assert proposal.confirmed?
    assert_equal "Added Bread to Groceries. Already there: Milk.", proposal.results.first["text"]
    assert_equal 1, @list.items.where("LOWER(name) = 'milk'").count

    again = draft(from_tool(items: "Eggs").to_payload)
    add("Eggs")
    again.confirm!
    assert_equal "failed", again.status
    assert_match "already on Groceries", again.error
  end

  test "empty, oversized and unreadable drafts are refused" do
    assert_equal "Name at least one item.", from_tool(items: " ; ")
    assert_match "Keep it to 20", from_tool(items: (1..21).map { "Thing #{it}" }.join("; "))
    assert_not from_tool(items: "#{"x" * 81}").valid?
    assert_not from_tool(items: "Rice: #{"2 kg " * 10}").valid?

    message = CoachMessage.create!(household: @household, user: @user, role: "assistant", content: "x")
    [ { "list_id" => @list.id, "items" => [] },
      { "list_id" => @list.id, "items" => "Milk" },
      { "list_id" => @list.id, "items" => [ { "name" => 5 } ] },
      { "list_id" => @list.id, "items" => Array.new(21) { |i| { "name" => "Item #{i}" } } } ].each do |payload|
      assert_raises(ActiveRecord::RecordInvalid, payload.inspect) do
        CoachProposal.create!(household: @household, user: @user, coach_message: message, lines: [ { "type" => "add_grocery_items" }.merge(payload) ])
      end
    end
  end

  test "which list: the only one; with several, the named one, otherwise ask" do
    bulk = @household.grocery_lists.create!(name: "Month-end bulk", created_by: @user)
    assert_match "several shopping lists: Groceries and Month-end bulk. Ask which one", from_tool(items: "Milk")
    assert_equal bulk.id, from_tool(items: "Rice", list: "bulk").list_id
    assert_equal @list.id, from_tool(items: "Milk", list: "groceries").list_id
    assert_match "no shopping list called Hardware", from_tool(items: "Nails", list: "Hardware")

    @household.grocery_lists.create!(name: "Groceries for Gogo", created_by: @user)
    assert_equal @list.id, from_tool(items: "Milk", list: "Groceries").list_id, "an exact name wins"
    assert_match "could be", from_tool(items: "Milk", list: "gro")

    bulk.update!(archived_at: Time.current)
    @household.grocery_lists.where(name: "Groceries for Gogo").update_all(archived_at: Time.current)
    assert_equal @list.id, from_tool(items: "Milk").list_id, "archived lists don't count"

    @list.update!(archived_at: Time.current)
    assert_match "no shopping list yet", from_tool(items: "Milk")
  end

  test "another household's list id never validates, at draft or confirm" do
    payload = { "type" => "add_grocery_items", "list_id" => @their_list.id, "items" => [ { "name" => "Milk" } ], "skipped" => [] }
    message = CoachMessage.create!(household: @household, user: @user, role: "assistant", content: "x")
    assert_raises(ActiveRecord::RecordInvalid) do
      CoachProposal.create!(household: @household, user: @user, coach_message: message, lines: [ payload ])
    end

    # A row tampered after drafting is refused at confirm, and nothing is added anywhere.
    proposal = draft(from_tool(items: "Milk").to_payload)
    proposal.update!(lines: [ payload ])
    proposal.confirm!
    assert_equal "failed", proposal.status
    assert_equal 0, @their_list.items.count
    assert_equal 0, @list.items.count
  end

  test "a member's private pocket list is never seen, named or drafted into by the household's coach" do
    pocket = Users::Pocket.find_or_create_for(@user, like: @household)
    pocket.grocery_lists.create!(name: "Just mine", created_by: @user)
    assert_match "no shopping list called Just mine", from_tool(items: "Chocolate", list: "Just mine")
    assert_equal @list.id, from_tool(items: "Milk").list_id, "the pocket's list doesn't make two"
    turn = Coach::Turn.new(@household, @user)
    names = Coach::Tools.for(@household, user: @user, turn: turn).index_by(&:name)["shopping_lists"].call[:lists].map { it[:name] }
    assert_equal [ "Groceries" ], names
  end

  test "a list archived since the draft fails the card and adds nothing" do
    proposal = draft(from_tool(items: "Milk; Bread").to_payload)
    @list.update!(archived_at: Time.current)
    proposal.confirm!
    assert_equal "failed", proposal.status
    assert_equal 0, @list.items.count
  end

  test "confirming twice adds once, with one broadcast for the list" do
    proposal = draft(from_tool(items: "Milk; Bread; Eggs").to_payload)
    stream = Turbo::StreamsChannel.send(:stream_name_from, [ @household, :groceries ])
    assert_broadcasts(stream, 3) do # summary, items, the lists-page card; the others are told through Notifications
      proposal.confirm!
      proposal.confirm!
      CoachProposal.find(proposal.id).confirm!
    end
    assert_equal 3, @list.items.count
  end

  test "all or nothing: a bad item rolls back the ones before it" do
    proposal = draft(from_tool(items: "Milk; Bread").to_payload)
    original = Groceries::AddItem.method(:call)
    calls = 0
    Groceries::AddItem.define_singleton_method(:call) do |**kw|
      calls += 1
      raise Groceries::Error, "The list said no." if calls == 2
      original.call(**kw)
    end
    proposal.confirm!
    assert_equal "failed", proposal.status
    assert_equal "The list said no.", proposal.error
    assert_equal 0, @list.items.count
  ensure
    Groceries::AddItem.define_singleton_method(:call, original) if original
  end

  test "a card line survives the round trip and its history note names the items" do
    proposal = draft(from_tool(items: "Milk; Bread").to_payload)
    loaded = CoachProposal.find(proposal.id).changes.first
    assert_equal [ { "name" => "Milk" }, { "name" => "Bread" } ], loaded.items
    assert_match "Add Milk and Bread to Groceries", proposal.history_note
  end

  test "a long list names the first few on the card line" do
    change = from_tool(items: %w[Milk Bread Eggs Rice Sugar Tea Jam].join("; "))
    assert_equal "Add Milk, Bread, Eggs, Rice, and 3 more to Groceries", change.summary
    assert_equal 7, change.detail.size
  end
end
