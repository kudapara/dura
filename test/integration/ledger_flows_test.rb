require "test_helper"

# The main F2–F6 flows through the real controllers, as a Turbo sheet would
# submit them.
class LedgerFlowsTest < ActionDispatch::IntegrationTest
  FRAME = { "Turbo-Frame" => "sheet", "Accept" => "text/vnd.turbo-stream.html, text/html" }.freeze

  setup do
    @household = create_household
    @user = owner_of(@household)
    @groceries, @transport = env(@household, "Groceries"), env(@household, "Transport")
    sign_in_as @user
  end

  test "the table renders every envelope, the piggy and the stamps" do
    get root_path
    assert_response :success
    assert_select ".slot", 4
    assert_select "#piggy_card"
    assert_select ".stamp", Gamification::Stamps::ALL.size
  end

  test "envelope labels sit above the flap and the piggy sits outside the envelope grid" do
    get root_path
    # The label tag is rendered after the flap (later sibling = painted on top), never inside the clipped front.
    assert_select ".env > .env-flap + .tag .label", 4
    assert_select ".env-front .label", 0
    # Piggy and stamps are their own blocks below the grid, so they can't overlap envelopes.
    assert_select ".tbl #piggy_card", 0
    assert_select ".tbl + #piggy_card"
    assert_select "ul.stampgrid > li.stamp", Gamification::Stamps::ALL.size
  end

  test "cash in from the sheet updates the table with turbo streams" do
    post cash_ins_path, headers: FRAME, params: { cash_in: { funding_source_id: @household.funding_sources.first.id,
      electronic: "420", cash: "400", splits: { @groceries.id => "120", @transport.id => "60", @household.piggy.id => "220" } } }

    assert_response :success
    assert_equal "text/vnd.turbo-stream.html", response.media_type
    assert_includes response.body, %(target="table_header")
    assert_includes response.body, "$20 lost to cash exchange"
    assert_equal 12_000, @groceries.reload.balance_cents
  end

  test "a cash in that doesn't add up re-renders the form with the error" do
    post cash_ins_path, headers: FRAME, params: { cash_in: { funding_source_id: @household.funding_sources.first.id,
      cash: "100", splits: { @groceries.id => "60" } } }
    assert_response :unprocessable_entity
    assert_includes response.body, "Splits add up to $60 but you have $100"
    assert_equal 0, @household.entries.count
  end

  test "borrowed spend, settle and undo through the controllers" do
    cash_in!(@household, { @groceries => 12_000, @transport => 6_000 })

    post envelope_spends_path(@groceries), headers: FRAME,
      params: { spend: { amount: "35", note: "Bread", cash_envelope_id: @transport.id } }
    assert_response :success
    assert_includes response.body, "Groceries</b> owes <b>Transport</b> $35"

    post settlements_path, headers: FRAME,
      params: { settlement: { debtor_id: @groceries.id, creditor_id: @transport.id, amount: "35", note: "Share of the taxi" } }
    assert_response :success
    assert_empty Ious::Calculator.new(@household).call

    settle = @household.entries.find_by!(kind: "settle")
    assert_equal "Share of the taxi", settle.note
    post reverse_entry_path(settle), headers: { "Accept" => "text/vnd.turbo-stream.html" }
    assert_response :success
    assert_equal 3_500, Ious::Calculator.new(@household).owed(@groceries.id, @transport.id)
  end

  test "forgive an IOU through the controller, then undo it" do
    cash_in!(@household, { @groceries => 12_000, @transport => 6_000 })
    spend!(@household, @groceries, 3_500, cash: @transport)

    get new_write_off_path(debtor_id: @groceries.id, creditor_id: @transport.id)
    assert_response :success

    post write_offs_path, headers: FRAME,
      params: { write_off: { debtor_id: @groceries.id, creditor_id: @transport.id, amount: "20", note: "Moving on" } }
    assert_response :success
    assert_includes response.body, "owes <b>Transport</b> $15"
    assert_equal 1_500, Ious::Calculator.new(@household).owed(@groceries.id, @transport.id)

    entry = @household.entries.find_by!(kind: "write_off")
    assert_equal "Moving on", entry.note
    post reverse_entry_path(entry), headers: { "Accept" => "text/vnd.turbo-stream.html" }
    assert_response :success
    assert_equal 3_500, Ious::Calculator.new(@household).owed(@groceries.id, @transport.id)
  end

  test "forgiving more than is owed re-renders the sheet with the error" do
    cash_in!(@household, { @transport => 6_000 })
    spend!(@household, @groceries, 3_500, cash: @transport)

    post write_offs_path, headers: FRAME,
      params: { write_off: { debtor_id: @groceries.id, creditor_id: @transport.id, amount: "40" } }
    assert_response :unprocessable_entity
    assert_includes response.body, "only owes Transport $35"
    assert_equal 3_500, Ious::Calculator.new(@household).owed(@groceries.id, @transport.id)
  end

  test "editing a spend amount" do
    cash_in!(@household, { @groceries => 12_000 })
    entry = spend!(@household, @groceries, 3_500)

    patch entry_path(entry), headers: FRAME, params: { entry: { amount: "20", note: "Fixed" } }
    assert_response :success
    assert entry.reload.voided?
    assert_equal 10_000, @groceries.reload.balance_cents
  end

  test "every sheet that ends in a move, settle or write-off offers an optional note" do
    cash_in!(@household, { @groceries => 12_000, @transport => 6_000 })
    spend!(@household, @groceries, 3_500, cash: @transport)

    get new_envelope_move_path(@groceries)
    assert_select "input#move_note[maxlength=500]"
    get new_settlement_path(debtor_id: @groceries.id, creditor_id: @transport.id)
    assert_select "input#settlement_note[maxlength=500]"
    get feed_piggy_path
    assert_select "input#feed_note[maxlength=500]"
    get new_write_off_path(debtor_id: @groceries.id, creditor_id: @transport.id)
    assert_select "input#write_off_note[maxlength=500]"
  end

  test "a move keeps its note, shows it in the list and the sheet, and the note is editable in place" do
    cash_in!(@household, { @groceries => 12_000, @transport => 6_000 })

    post envelope_moves_path(@groceries), headers: FRAME,
      params: { move: { to_id: @transport.id, amount: "10", note: "Bus fare" } }
    assert_response :success
    move = @household.entries.find_by!(kind: "move")
    assert_equal "Bus fare", move.note
    assert_equal [ 11_000, 7_000 ], [ @groceries.reload.balance_cents, @transport.reload.balance_cents ]

    get entries_path
    assert_includes response.body, "Bus fare"
    get entry_path(move)
    assert_includes response.body, "Bus fare"

    patch entry_path(move), headers: FRAME, params: { entry: { note: "Bus fare, corrected" } }
    assert_response :success
    move.reload
    assert_equal "Bus fare, corrected", move.note
    assert_equal [ 11_000, 7_000 ], [ @groceries.reload.balance_cents, @transport.reload.balance_cents ]
    edit = move.note_edits.sole
    assert_equal [ @user, "Bus fare" ], [ edit.user, edit.previous_note ]
  end

  test "another household's entry can't be note-edited" do
    other = create_household(name: "Other family")
    their_move = Ledger::MoveCash.call(household: other, user: owner_of(other),
      from_id: env(other, "Groceries").id, to_id: env(other, "Transport").id, amount_cents: 100)

    patch entry_path(their_move), headers: FRAME, params: { entry: { note: "Mine now" } }
    assert_response :not_found
    assert_nil their_move.reload.note
  end

  test "counting cash with a difference books an adjustment" do
    cash_in!(@household, { @groceries => 2_500 })
    post envelope_cash_counts_path(@groceries), headers: FRAME, params: { cash_count: { counted: "22", reason: "lost" } }
    assert_response :success
    assert_equal 2_200, @groceries.reload.balance_cents
  end

  test "non-turbo submissions redirect back to the table" do
    cash_in!(@household, { @groceries => 2_500 })
    post envelope_spends_path(@groceries), params: { spend: { amount: "5" } }
    assert_redirected_to root_path
  end

  test "return_to only allows local paths" do
    cash_in!(@household, { @groceries => 2_500 })
    post envelope_spends_path(@groceries), params: { spend: { amount: "5" }, return_to: "//evil.example" }
    assert_redirected_to root_path
    post envelope_spends_path(@groceries), params: { spend: { amount: "5" }, return_to: "/count_everything?step=1" }
    assert_redirected_to "/count_everything?step=1"
  end

  test "activity filters by envelope, kind and month and pages" do
    cash_in!(@household, { @groceries => 50_000, @transport => 1_000 })
    30.times { spend!(@household, @groceries, 100) }
    spend!(@household, @transport, 100)

    get entries_path(envelope_id: @transport.id, kind: "spend")
    assert_select "#activity_entries li", 1

    get entries_path
    assert_select "#activity_entries li", EntriesController::PER_PAGE
    assert_select "turbo-frame#entries_page_2"
  end

  test "envelopes can be created, edited and archived when empty" do
    post envelopes_path, params: { envelope: { name: "Rent", emoji: "🏠", monthly_budget: "300", color: Envelope::COLORS.first } }
    rent = @household.envelopes.find_by!(name: "Rent")
    assert_equal 30_000, rent.monthly_budget_cents

    patch envelope_path(rent), params: { envelope: { name: "Rent & rates", monthly_budget: "350" } }
    assert_equal "Rent & rates", rent.reload.name

    delete envelope_path(rent)
    assert rent.reload.archived?
  end

  test "month summary and exports render" do
    cash_in!(@household, { @groceries => 5_000 }, electronic: 5_200)
    spend!(@household, @groceries, 1_000)

    get month_summary_path
    assert_response :success
    assert_select "table.summary"

    get export_path(format: :csv)
    assert_equal "text/csv", response.media_type
    assert_includes response.body, "envelope:Groceries"
  end
end
