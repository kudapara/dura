require "test_helper"

# PRD §4.2: a member of one household can never read or write another
# household's data, whatever ids they put in the URL or the form.
class TenancyTest < ActionDispatch::IntegrationTest
  setup do
    @mine = create_household(name: "Mine")
    @me = owner_of(@mine)
    @theirs = create_household(name: "Theirs")
    @their_groceries = env(@theirs, "Groceries")
    @their_entry = cash_in!(@theirs, { @their_groceries => 5_000, env(@theirs, "Transport") => 1_000 })
    sign_in_as @me
  end

  test "cannot open another household's envelope pages" do
    [ envelope_path(@their_groceries), edit_envelope_path(@their_groceries),
      new_envelope_spend_path(@their_groceries), new_envelope_move_path(@their_groceries),
      new_envelope_cash_count_path(@their_groceries), entry_path(@their_entry),
      edit_entry_path(@their_entry), receipt_path(@their_entry) ].each do |path|
      get path
      assert_response :not_found, "#{path} leaked"
    end
  end

  test "cannot spend from, move or count another household's cash" do
    post envelope_spends_path(@their_groceries), params: { spend: { amount: "10" } }
    assert_response :not_found

    my_groceries = env(@mine, "Groceries")
    post envelope_moves_path(my_groceries), params: { move: { to_id: @their_groceries.id, amount: "1" } }
    assert_response :not_found

    post envelope_spends_path(my_groceries), params: { spend: { amount: "10", cash_envelope_id: @their_groceries.id } }
    assert_response :not_found

    post envelope_cash_counts_path(@their_groceries), params: { cash_count: { counted: "0", reason: "lost" } }
    assert_response :not_found

    assert_equal 5_000, @their_groceries.reload.balance_cents
    assert_equal 1, @theirs.entries.count
  end

  test "cannot stuff another household's envelope during cash in" do
    post cash_ins_path, params: { cash_in: { funding_source_id: @mine.funding_sources.first.id, electronic: "10", cash: "10",
      splits: { @their_groceries.id => "10" } } }
    assert_response :not_found
    assert_equal 5_000, @their_groceries.reload.balance_cents
  end

  test "cannot undo or edit another household's entries" do
    post reverse_entry_path(@their_entry)
    assert_response :not_found
    patch entry_path(@their_entry), params: { entry: { amount: "1" } }
    assert_response :not_found
    assert_not @their_entry.reload.voided?
  end

  test "cannot read or receive another household's expected income" do
    their_income = @theirs.expected_incomes.create!(name: "Their salary", amount_cents: 9_000,
      expected_on: Date.new(2026, 12, 25), repeat: "none",
      funding_source: @theirs.funding_sources.first, created_by: owner_of(@theirs))
    ExpectedIncomes::Occurrences.ensure_for(@theirs, from: Date.new(2026, 12, 25), to: Date.new(2026, 12, 25))
    occurrence = their_income.occurrences.first

    [ expected_income_path(their_income), edit_expected_income_path(their_income) ].each do |path|
      get path
      assert_response :not_found, "#{path} leaked"
    end
    post archive_expected_income_path(their_income)
    assert_response :not_found
    post receive_expected_income_occurrence_path(their_income, occurrence), params: { entry_id: @their_entry.id }
    assert_response :not_found
    assert_not occurrence.reload.received?

    get expected_incomes_path
    assert_response :success
    assert_no_match "Their salary", response.body
  end

  test "cannot read, change or finish another household's shopping list" do
    their_owner = owner_of(@theirs)
    list = @theirs.grocery_lists.create!(name: "Their groceries", envelope: @their_groceries, created_by: their_owner)
    item = Groceries::AddItem.call(list: list, user: their_owner, name: "Their bread", estimate: "2")
    Groceries::Tick.call(item: item, user: their_owner)

    [ grocery_list_path(list), edit_grocery_list_path(list), new_grocery_list_finish_path(list),
      edit_grocery_list_item_path(list, item) ].each do |path|
      get path
      assert_response :not_found, "#{path} leaked"
    end
    patch grocery_list_path(list), params: { grocery_list: { name: "Mine now" } }
    assert_response :not_found
    [ archive_grocery_list_path(list), clear_grocery_list_path(list), grocery_list_items_path(list),
      claim_grocery_list_item_path(list, item), tick_grocery_list_item_path(list, item),
      grocery_list_finish_path(list) ].each do |path|
      post path, params: { item: { name: "x" }, finish: { amount: "1" } }
      assert_response :not_found, "POST #{path} leaked"
    end
    delete tick_grocery_list_item_path(list, item)
    assert_response :not_found
    delete grocery_list_item_path(list, item)
    assert_response :not_found

    # My own list can't point at their envelope or finish into it.
    post grocery_lists_path, params: { grocery_list: { name: "Sneaky", envelope_id: @their_groceries.id } }
    assert_response :not_found
    mine = @mine.grocery_lists.create!(name: "Mine", envelope: env(@mine, "Groceries"), created_by: @me)
    Groceries::Tick.call(item: Groceries::AddItem.call(list: mine, user: @me, name: "Milk"), user: @me)
    post grocery_list_finish_path(mine), params: { finish: { amount: "1", envelope_id: @their_groceries.id } }
    assert_response :not_found

    get grocery_lists_path
    assert_no_match "Their groceries", response.body
    item.reload
    assert_equal [ "Their bread", false, true ], [ item.name, item.done?, item.ticked? ]
    assert_equal "Their groceries", list.reload.name
    assert_not list.archived?
    assert_equal 1, @theirs.entries.count
    assert_equal 0, @mine.entries.count
  end

  test "cannot switch into, update or delete a household you don't belong to" do
    post switch_household_path(@theirs)
    assert_response :not_found
    delete household_path(@theirs), params: { confirm_name: "Theirs" }
    assert_response :not_found
    assert Household.exists?(@theirs.id)
    assert_equal 1, @theirs.memberships.count
  end

  test "a forged session household id falls back to your own" do
    get root_path
    assert_response :success
    assert_select ".hh", text: "Mine"
    assert_no_match "Theirs", response.body
  end

  test "activity and exports contain only your household" do
    cash_in!(@mine, { env(@mine, "Gas") => 700 })

    get entries_path
    assert_response :success
    assert_select "#activity_entries li.erow-li", 1

    get export_path(format: :json)
    data = JSON.parse(response.body)
    assert_equal "Mine", data["household"]["name"]
    assert_equal @mine.entries.ids.sort, data["entries"].map { it["id"] }.sort
    assert_not_includes data["entries"].map { it["id"] }, @their_entry.id
    assert_equal @mine.envelopes.ids.sort, data["envelopes"].map { it["id"] }.sort
  end

  test "settlements cannot reference another household's envelopes" do
    get new_settlement_path(debtor_id: @their_groceries.id, creditor_id: env(@theirs, "Transport").id)
    assert_response :not_found
  end

  test "write-offs cannot reference another household's envelopes" do
    get new_write_off_path(debtor_id: @their_groceries.id, creditor_id: env(@theirs, "Transport").id)
    assert_response :not_found
    post write_offs_path, params: { write_off: { debtor_id: @their_groceries.id,
      creditor_id: env(@theirs, "Transport").id, amount: "1" } }
    assert_response :not_found
  end

  test "envelope filter in activity cannot probe another household" do
    get entries_path(envelope_id: @their_groceries.id)
    assert_response :not_found
  end

  test "cannot read, pay, correct, edit, close or reopen another household's debts, nor spend their envelopes" do
    their_debt = Debts::Add.call(household: @theirs, user: owner_of(@theirs),
      attributes: { name: "Their card", balance: "500", rate: "20", minimum_payment: "25" })
    [ debt_path(their_debt), edit_debt_path(their_debt), new_debt_payment_path(their_debt),
      new_debt_balance_path(their_debt) ].each do |path|
      get path
      assert_response :not_found, "#{path} leaked"
    end
    post debt_payments_path(their_debt), params: { payment: { amount: "10" } }
    assert_response :not_found
    post debt_balance_path(their_debt), params: { correction: { balance: "1" } }
    assert_response :not_found
    patch debt_path(their_debt), params: { debt: { name: "Mine now" } }
    assert_response :not_found
    post close_debt_path(their_debt, as: "archived")
    assert_response :not_found
    post reopen_debt_path(their_debt)
    assert_response :not_found
    assert_equal [ "Their card", 50_000, "active" ], their_debt.reload.then { [ it.name, it.balance_cents, it.status ] }

    # My own debt, paid "as a spend" from their envelope: refused, nothing written.
    mine = Debts::Add.call(household: @mine, user: @me, attributes: { name: "My card", balance: "500" })
    post debt_payments_path(mine), params: { payment: { amount: "10", record_spend_from: @their_groceries.id } }
    assert_response :not_found
    assert_equal 50_000, mine.reload.balance_cents
    assert_equal 5_000, @their_groceries.reload.balance_cents

    get debt_plan_path
    assert_response :success
    assert_no_match "Their card", response.body
  end

  test "cannot see or answer another household's coach card" do
    their_owner = owner_of(@theirs)
    message = CoachMessage.create!(household: @theirs, user: their_owner, role: "assistant", content: "Card")
    proposal = CoachProposal.create!(household: @theirs, user: their_owner, coach_message: message,
      lines: [ { "type" => "spend", "budget_envelope_id" => @their_groceries.id, "cash_envelope_id" => @their_groceries.id, "amount_cents" => 100 } ])
    post confirm_coach_proposal_path(proposal)
    assert_response :not_found
    post dismiss_coach_proposal_path(proposal)
    assert_response :not_found
    assert proposal.reload.pending?
    assert_equal 5_000, @their_groceries.reload.balance_cents
  end
end
