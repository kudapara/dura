require "test_helper"

# Multi-currency through the real controllers: a ZiG envelope, the exchange
# sheet, "change then pay", and tenancy on every new route.
class MultiCurrencyWebTest < ActionDispatch::IntegrationTest
  FRAME = { "Turbo-Frame" => "sheet", "Accept" => "text/vnd.turbo-stream.html, text/html" }.freeze

  setup do
    @household = create_household
    @user = owner_of(@household)
    @groceries = env(@household, "Groceries")
    cash_in!(@household, { @groceries => 10_000 })
    sign_in_as @user
  end

  def zig_envelope
    @household.envelopes.find_by!(name: "ZiG transport")
  end

  test "a single-currency household sees no Change money action and no open currency field" do
    get envelope_path(@groceries)
    assert_response :success
    assert_no_match "Change money", response.body
    get new_envelope_path
    assert_select "details.env-cur:not([open]) summary", text: /Currency\s*US dollar/
  end

  test "an envelope can be added in another currency" do
    post envelopes_path, params: { envelope: { name: "ZiG transport", emoji: "🚌", monthly_budget: "600", currency_code: "ZWG" } }
    assert_redirected_to root_path
    assert_equal "ZWG", zig_envelope.currency_code
    assert_equal 60_000, zig_envelope.monthly_budget_cents
  end

  test "the piggy can't be moved to another currency" do
    piggy = @household.piggy
    assert_not piggy.update(currency_code: "ZWG")
  end

  test "an exchange from the sheet moves both envelopes and shows both amounts" do
    @household.envelopes.create!(name: "ZiG transport", currency_code: "ZWG")
    get envelope_path(@groceries)
    assert_select "a[href=?]", new_envelope_exchange_path(@groceries), text: "Change money"

    get new_envelope_exchange_path(@groceries)
    assert_response :success
    assert_select "select#exchange_to_id option", text: /ZiG transport/

    post envelope_exchanges_path(@groceries), headers: FRAME,
      params: { exchange: { to_id: zig_envelope.id, from_amount: "1", to_amount: "30", note: "Street" } }
    assert_response :success
    assert_equal 9_900, @groceries.reload.balance_cents
    assert_equal 3_000, zig_envelope.balance_cents

    get envelope_path(zig_envelope)
    assert_match "ZiG30.00", response.body
    assert_match "Changed $1.00 to ZiG30.00", response.body
    assert_match "ZiG30 per $1", response.body
  end

  test "the next exchange form remembers the rate and its date" do
    @household.envelopes.create!(name: "ZiG transport", currency_code: "ZWG")
    travel_to Time.zone.local(2026, 12, 9, 10) do
      Ledger::Exchange.call(household: @household, user: @user, from_id: @groceries.id, to_id: zig_envelope.id,
        from_cents: 100, to_cents: 3_000)
    end
    get new_envelope_exchange_path(@groceries)
    assert_select "option[data-num='30'][data-den='1']"
    assert_match "Last used ZiG30 per $1", response.body
  end

  test "an exchange is refused with a message when the amounts are missing" do
    @household.envelopes.create!(name: "ZiG transport", currency_code: "ZWG")
    post envelope_exchanges_path(@groceries), params: { exchange: { to_id: zig_envelope.id, from_amount: "1", to_amount: "" } }
    assert_response :unprocessable_entity
    assert_match "What you got must be more than zero", response.body
    assert_equal 10_000, @groceries.reload.balance_cents
  end

  test "change then pay from the spend sheet books two entries" do
    @household.envelopes.create!(name: "ZiG transport", currency_code: "ZWG")
    get new_envelope_spend_path(zig_envelope)
    assert_select "select#spend_cash_envelope_id option[value]:not([value='']):not([disabled])", 1
    assert_select "select#spend_change_from_id option", text: /Groceries/

    post envelope_spends_path(zig_envelope), headers: FRAME, params: { spend: { amount: "10", note: "Kombi",
      cash_envelope_id: zig_envelope.id, change_from_id: @groceries.id, change_handed: "1", change_worth: "30" } }
    assert_response :success
    assert_equal 9_900, @groceries.reload.balance_cents
    assert_equal 2_000, zig_envelope.reload.balance_cents
    assert_equal %w[cash_in exchange spend], @household.entries.order(:id).pluck(:kind)
  end

  test "a cross-currency spend is refused with the exchange-first message" do
    @household.envelopes.create!(name: "ZiG transport", currency_code: "ZWG")
    post envelope_spends_path(zig_envelope), params: { spend: { amount: "10", cash_envelope_id: @groceries.id } }
    assert_response :unprocessable_entity
    assert_match "Change the money first", response.body
  end

  test "tenancy: another household's envelopes can't be used in an exchange" do
    other = create_household(name: "Theirs")
    theirs = other.envelopes.create!(name: "Their ZiG", currency_code: "ZWG")
    get new_envelope_exchange_path(theirs)
    assert_response :not_found
    post envelope_exchanges_path(theirs), params: { exchange: { to_id: @groceries.id, from_amount: "1", to_amount: "1" } }
    assert_response :not_found
    post envelope_exchanges_path(@groceries), params: { exchange: { to_id: theirs.id, from_amount: "1", to_amount: "30" } }
    assert_response :unprocessable_entity
    post envelope_spends_path(@groceries), params: { spend: { amount: "1", change_from_id: theirs.id, change_handed: "1", change_worth: "1" } }
    assert_response :not_found
    assert_equal 0, theirs.reload.balance_cents
    assert_equal 10_000, @groceries.reload.balance_cents
    assert_equal 0, Exchange.count
  end
end
