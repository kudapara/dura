require "test_helper"

# The one-sheet spend (spends/new): reachable with or without an envelope,
# last-used envelope first, server errors under the field, undo toast.
class SpendSheetTest < ActionDispatch::IntegrationTest
  FRAME = { "Turbo-Frame" => "sheet", "Accept" => "text/vnd.turbo-stream.html, text/html" }.freeze

  setup do
    @household = create_household
    @user = owner_of(@household)
    @groceries, @transport = env(@household, "Groceries"), env(@household, "Transport")
    cash_in!(@household, { @groceries => 5_000, @transport => 2_000 })
    sign_in_as @user
  end

  test "opens without an envelope, with the last one used selected first" do
    spend!(@household, @transport, 100)
    get new_spend_path, headers: { "Turbo-Frame" => "sheet" }
    assert_response :success
    assert_select "turbo-frame#sheet h2#sheet-title", "Record a spend"
    assert_select ".money-field.money-hero .cur", "$"
    assert_select "input#spend_amount[inputmode=decimal][autofocus]"
    assert_select ".env-opts .env-opt:first-child input[value=?][checked]", @transport.id.to_s
    assert_select "details.spend-more:not([open]) #spend_note"
    assert_select "button[type=submit]", "Record spend"
  end

  test "offers to scan a receipt instead, from the sheet" do
    get new_spend_path, headers: { "Turbo-Frame" => "sheet" }
    assert_select ".spend-scan [data-controller=scan] a[href=?][data-turbo-frame=_top]", new_receipt_scan_path, text: /Scan a receipt instead/
  end

  test "opened from an envelope, that envelope comes first and is selected" do
    spend!(@household, @transport, 100)
    get new_envelope_spend_path(@groceries), headers: { "Turbo-Frame" => "sheet" }
    assert_select ".env-opts .env-opt:first-child input[value=?][checked]", @groceries.id.to_s
  end

  test "records against the chosen chip, closes the sheet and offers undo" do
    post spends_path, headers: FRAME, params: { spend: { amount: "1,240.50", envelope_id: @groceries.id, note: "Fridge" } }
    assert_response :success
    entry = @household.entries.where(kind: "spend").sole
    assert_equal [ 124_050, @groceries.id ], [ entry.spend.amount_cents, entry.spend.budget_envelope_id ]
    assert_equal(-119_050, @groceries.reload.balance_cents, "overdraws are allowed, after the sheet's warning")
    assert_includes response.body, %(<turbo-stream action="update" target="sheet">)
    assert_includes response.body, %(target="#{ActionView::RecordIdentifier.dom_id(@groceries, :card)}")
    # The Undo toast is an effects step (lib/fx.js toast with an action).
    effects = JSON.parse(Nokogiri::HTML5.fragment(response.body).at_css("turbo-stream[action=effects]")["data-effects"])
    toast = effects.find { it[0] == "toast" && it[2].start_with?("Recorded") }
    assert_equal "Recorded $1,240.50 from Groceries", toast[2]
    assert_equal({ "label" => "Undo", "href" => reverse_entry_path(entry), "method" => "post" }, toast[3]["action"])

    post reverse_entry_path(entry), headers: { "Accept" => "text/vnd.turbo-stream.html" }
    assert_equal 5_000, @groceries.reload.balance_cents
  end

  test "an earlier day is kept; a future one is refused" do
    day = @household.today - 2
    post spends_path, headers: FRAME, params: { spend: { amount: "5", envelope_id: @groceries.id, date: day.iso8601 } }
    assert_equal day, @household.entries.where(kind: "spend").sole.occurred_at.in_time_zone(@household.zone).to_date

    post spends_path, headers: FRAME, params: { spend: { amount: "5", envelope_id: @groceries.id, date: (@household.today + 1).iso8601 } }
    assert_response :unprocessable_entity
    assert_select ".err", /can't be dated in the future/
  end

  test "an amount error is shown under the amount field, inside the sheet, with the form kept" do
    post spends_path, headers: FRAME, params: { spend: { amount: "0", envelope_id: @transport.id, note: "Bus" } }
    assert_response :unprocessable_entity
    assert_select "turbo-frame#sheet"
    assert_select "input#spend_amount[aria-invalid=true][aria-describedby~=spend_amount_error]"
    assert_select ".money-field + p#spend_amount_error.field-err[role=alert]", /more than zero/
    assert_select ".env-opt input[value=?][checked]", @transport.id.to_s
    assert_select "details.spend-more[open] #spend_note[value=Bus]"
  end

  test "a new household with no envelopes gets a way to make one" do
    @household.envelopes.spendable.each { it.update_columns(archived_at: Time.current) }
    get new_spend_path, headers: { "Turbo-Frame" => "sheet" }
    assert_select ".sheet-empty h3", "No envelopes to spend from"
    assert_select ".sheet-empty a[href=?]", new_envelope_path
  end

  test "a move that empties the source is allowed and an empty amount says so in place" do
    post envelope_moves_path(@groceries), headers: FRAME, params: { move: { to_id: @transport.id, amount: "" } }
    assert_response :unprocessable_entity
    assert_select "#move_amount_error.field-err", /more than zero/
    get new_envelope_move_path(@groceries), headers: { "Turbo-Frame" => "sheet" }
    assert_select "form[data-move-from-balance-value='5000']"
  end
end
