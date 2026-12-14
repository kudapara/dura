require "test_helper"

# docs/api.md, end to end: every endpoint, the auth and tenancy rules, the
# money parsing rule (units, never cents, unless the field says _cents) and
# idempotent retries.
class ApiTest < ActionDispatch::IntegrationTest
  setup do
    @household = create_household(name: "Kitchen")
    @user = owner_of(@household)
    @groceries = env(@household, "Groceries")
    @transport = env(@household, "Transport")
    @token = Session.issue_token!(user: @user, name: "Test agent").token
  end

  def api(method, path, params: nil, headers: {}, token: @token, as: :json)
    headers = headers.merge("Authorization" => "Bearer #{token}") if token
    send(method, "/api/v1#{path}", params: params, headers: headers, as: params.nil? || as == :multipart ? nil : as)
    response.parsed_body
  end

  def hh(path = "") = "/households/#{@household.id}#{path}"

  test "auth: email and password issue a token, which works until revoked" do
    body = api(:post, "/tokens", params: { email_address: @user.email_address, password: "password123", name: "CLI" }, token: nil)
    assert_response :created
    token = body.dig("data", "token")
    assert_match(/\Adura_\w{40}\z/, token)
    assert_nil Session.find_by(token_digest: token), "plain token must not be stored"

    assert_equal @user.id, api(:get, "/me", token: token).dig("data", "id")
    assert_equal [ @household.id ], response.parsed_body.dig("data", "households").map { |h| h["id"] }

    api(:delete, "/tokens/current", token: token)
    assert_response :no_content
    api(:get, "/me", token: token)
    assert_response :unauthorized
  end

  test "auth: wrong password, missing and bogus tokens are refused" do
    api(:post, "/tokens", params: { email_address: @user.email_address, password: "nope-nope" }, token: nil)
    assert_response :unauthorized
    assert_equal "invalid_credentials", response.parsed_body.dig("error", "code")

    api(:get, "/me", token: nil)
    assert_response :unauthorized
    api(:get, "/me", token: "dura_#{"x" * 40}")
    assert_response :unauthorized
    # A browser session id is not a token.
    api(:get, "/me", token: @user.sessions.create!.id.to_s)
    assert_response :unauthorized
  end

  test "tokens can be listed and revoked by id; the list never shows the token" do
    other = Session.issue_token!(user: @user, name: "Old script")
    body = api(:get, "/tokens")
    assert_equal [ "Old script", "Test agent" ].sort, body["data"].map { |t| t["name"] }.sort
    assert body["data"].none? { |t| t.key?("token") }

    api(:delete, "/tokens/#{other.id}")
    assert_response :no_content
    assert_not Session.exists?(other.id)
  end

  test "unknown endpoints answer JSON 404s" do
    api(:get, "/nope")
    assert_response :not_found
    assert_equal "route_not_found", response.parsed_body.dig("error", "code")
    get "/api/v2/anything"
    assert_response :not_found
    assert_equal "route_not_found", response.parsed_body.dig("error", "code")
  end

  test "households and the table" do
    body = api(:get, "/households")
    assert_equal [ "Kitchen" ], body["data"].map { |h| h["name"] }
    assert_equal "owner", body["data"].first["role"]

    cash_in!(@household, { @groceries => 5_000, @transport => 2_000 })
    data = api(:get, hh)["data"]
    assert_equal 7_000, data.dig("totals", "cash_in_envelopes_cents")
    assert_equal "$70.00", data.dig("totals", "cash_in_envelopes")
    groceries = data["envelopes"].find { |e| e["name"] == "Groceries" }
    assert_equal 5_000, groceries["balance_cents"]
    assert data["envelopes"].any? { |e| e["kind"] == "piggy" }
    assert_equal 0, data["receipts_to_check"]
  end

  test "tenancy: another household's ids are 404s everywhere" do
    theirs = create_household(name: "Theirs")
    their_env = env(theirs, "Groceries")
    their_entry = cash_in!(theirs, { their_env => 1_000 })

    api(:get, "/households/#{theirs.id}")
    assert_response :not_found
    api(:get, "/households/#{theirs.id}/envelopes")
    assert_response :not_found
    api(:post, "/households/#{theirs.id}/spends", params: { envelope_id: their_env.id, amount: "5" })
    assert_response :not_found

    # My household, their ids.
    api(:get, hh("/envelopes/#{their_env.id}"))
    assert_response :not_found
    api(:get, hh("/entries/#{their_entry.id}"))
    assert_response :not_found
    api(:post, hh("/spends"), params: { envelope_id: @groceries.id, paid_from_envelope_id: their_env.id, amount: "5" })
    assert_response :not_found
    api(:post, hh("/moves"), params: { from_envelope_id: @groceries.id, to_envelope_id: their_env.id, amount: "1" })
    assert_response :not_found
    api(:post, hh("/entries/#{their_entry.id}/reverse"))
    assert_response :not_found

    assert_equal 1_000, their_env.reload.balance_cents
    assert_equal 1, theirs.entries.count
  end

  test "envelopes: create, read, update, archive" do
    body = api(:post, hh("/envelopes"), params: { name: "Pharmacy", emoji: "💊", monthly_budget: "45.50" })
    assert_response :created
    id = body.dig("data", "id")
    assert_equal 4_550, body.dig("data", "monthly_budget_cents")

    api(:patch, hh("/envelopes/#{id}"), params: { monthly_budget_cents: 6_000, name: "Medicine" })
    assert_response :ok
    assert_equal [ "Medicine", 6_000 ], [ response.parsed_body.dig("data", "name"), response.parsed_body.dig("data", "monthly_budget_cents") ]

    assert_includes api(:get, hh("/envelopes"))["data"].map { |e| e["name"] }, "Medicine"
    assert_equal [], api(:get, hh("/envelopes/#{id}")).dig("data", "recent_entries")

    api(:delete, hh("/envelopes/#{id}"))
    assert_response :ok
    assert response.parsed_body.dig("data", "archived")
    assert_not_includes api(:get, hh("/envelopes"))["data"].map { |e| e["name"] }, "Medicine"
    assert_includes api(:get, hh("/envelopes"), params: { include_archived: "true" }, as: nil)["data"].map { |e| e["name"] }, "Medicine"

    api(:post, hh("/envelopes"), params: { name: "" })
    assert_response :unprocessable_entity
    assert_equal "invalid", response.parsed_body.dig("error", "code")
  end

  test "archiving an envelope with cash in it is refused" do
    cash_in!(@household, { @groceries => 1_000 })
    api(:delete, hh("/envelopes/#{@groceries.id}"))
    assert_response :unprocessable_entity
    assert_equal "ledger_error", response.parsed_body.dig("error", "code")
  end

  test "envelope order: PUT the whole list, get the envelopes back in order" do
    gas, airtime = env(@household, "Gas"), env(@household, "Airtime & data")
    ids = [ airtime.id, @transport.id, gas.id, @groceries.id ]
    assert_turbo_stream_broadcasts([ @household, :ledger ], count: 1) do
      api(:put, hh("/envelopes/order"), params: { envelope_ids: ids })
    end
    assert_response :ok
    data = response.parsed_body["data"]
    assert_equal ids, data.map { |e| e["id"] }
    assert_equal [ 1, 2, 3, 4 ], data.map { |e| e["position"] }
    assert_equal ids, api(:get, hh("/envelopes"))["data"].reject { |e| e["kind"] == "piggy" }.map { |e| e["id"] }
    assert_equal 1000, @household.envelopes.find_by!(kind: "piggy").position
  end

  test "envelope order: a stale list is a 409 with the current ids; nothing is written" do
    before = @household.envelopes.spendable.ordered.ids
    pharmacy = api(:post, hh("/envelopes"), params: { name: "Pharmacy" }).dig("data", "id")
    api(:put, hh("/envelopes/order"), params: { envelope_ids: before.reverse }, headers: { "Idempotency-Key" => "order-1" })
    assert_response :conflict
    error = response.parsed_body["error"]
    assert_equal "arrangement_stale", error["code"]
    assert_equal before + [ pharmacy ], error.dig("details", "envelope_ids")
    assert_equal before + [ pharmacy ], @household.envelopes.spendable.ordered.ids
    # Nothing was written, so the key is free for the retry with the fresh list.
    assert_not IdempotencyKey.exists?(key: "order-1")
  end

  test "envelope order: unknown, foreign, piggy or duplicate ids are 422s; another household is a 404" do
    theirs = create_household(name: "Theirs")
    mine = @household.envelopes.spendable.ordered.ids
    piggy = @household.envelopes.find_by!(kind: "piggy").id
    [ mine + [ env(theirs, "Gas").id ], mine + [ 999_999 ], mine + [ piggy ], mine + [ mine.first ], [ "groceries" ] ].each do |list|
      api(:put, hh("/envelopes/order"), params: { envelope_ids: list })
      assert_response :unprocessable_entity
      assert_equal "invalid_envelope_ids", response.parsed_body.dig("error", "code")
    end
    api(:put, hh("/envelopes/order"), params: {})
    assert_response :bad_request

    their_ids = theirs.envelopes.spendable.ordered.ids
    api(:put, "/households/#{theirs.id}/envelopes/order", params: { envelope_ids: their_ids.reverse })
    assert_response :not_found
    assert_equal mine, @household.envelopes.spendable.ordered.ids
    assert_equal their_ids, theirs.envelopes.spendable.ordered.ids
  end

  test "envelope order: a retried PUT with the same Idempotency-Key is replayed" do
    ids = @household.envelopes.spendable.ordered.ids.reverse
    headers = { "Idempotency-Key" => "arrange-1" }
    first = api(:put, hh("/envelopes/order"), params: { envelope_ids: ids }, headers: headers)
    assert_response :ok
    second = api(:put, hh("/envelopes/order"), params: { envelope_ids: ids }, headers: headers)
    assert_response :ok
    assert_equal "true", response.headers["Idempotent-Replayed"]
    assert_equal first, second
  end

  test "cash in with splits as a list or an object, units or cents" do
    source = @household.funding_sources.first
    body = api(:post, hh("/cash_ins"), params: {
      funding_source_id: source.id, electronic: "105", cash: 100,
      splits: [ { envelope_id: @groceries.id, amount: "60" }, { envelope_id: @transport.id, amount_cents: 4_000 } ]
    })
    assert_response :created
    assert_equal 500, body.dig("data", "entry", "cash_in", "exchange_cost_cents")
    assert_equal({ "Groceries" => 6_000, "Transport" => 4_000 },
      body.dig("data", "envelopes").to_h { |e| [ e["name"], e["balance_cents"] ] })

    api(:post, hh("/cash_ins"), params: { cash: "10", splits: { @groceries.id.to_s => "10" } })
    assert_response :created
    assert_equal 7_000, @groceries.reload.balance_cents

    api(:post, hh("/cash_ins"), params: { cash: "10", splits: { @groceries.id.to_s => "9" } })
    assert_response :unprocessable_entity
    assert_match(/add up/, response.parsed_body.dig("error", "message"))
    assert_ledger_consistent @household
  end

  test "spends: amounts are currency units, borrowing creates an IOU, settle squares it" do
    cash_in!(@household, { @groceries => 10_000, @transport => 5_000 })

    # A bare number means units: 12 is twelve dollars, not twelve cents.
    body = api(:post, hh("/spends"), params: { envelope_id: @groceries.id, amount: 12, note: "Bread and milk" })
    assert_response :created
    assert_equal 1_200, body.dig("data", "entry", "spend", "amount_cents")
    assert_equal "Spent $12.00 from Groceries: Bread and milk", body.dig("data", "entry", "summary")
    assert_equal 8_800, body.dig("data", "envelopes").first["balance_cents"]

    body = api(:post, hh("/spends"), params: { envelope_id: @groceries.id, paid_from_envelope_id: @transport.id, amount_cents: 2_550 })
    assert_response :created
    assert body.dig("data", "entry", "spend", "borrowed")

    ious = api(:get, hh("/ious"))["data"]
    assert_equal [ [ @groceries.id, @transport.id, 2_550 ] ], ious.map { |i| [ i["debtor_envelope_id"], i["creditor_envelope_id"], i["amount_cents"] ] }

    body = api(:post, hh("/settlements"), params: { debtor_envelope_id: @groceries.id, creditor_envelope_id: @transport.id })
    assert_response :created
    assert_equal [], body.dig("data", "ious")
    assert_equal [], api(:get, hh("/ious"))["data"]
    assert_ledger_consistent @household
  end

  test "spends: validation errors and bad input" do
    cash_in!(@household, { @groceries => 1_000 })
    api(:post, hh("/spends"), params: { envelope_id: @groceries.id, amount: "0" })
    assert_response :unprocessable_entity
    api(:post, hh("/spends"), params: { envelope_id: @groceries.id })
    assert_response :bad_request
    assert_equal "parameter_missing", response.parsed_body.dig("error", "code")
    api(:post, hh("/spends"), params: { envelope_id: @groceries.id, amount: "lots" })
    assert_response :bad_request
    api(:post, hh("/spends"), params: { envelope_id: @groceries.id, amount_cents: "12.5" })
    assert_response :bad_request
    api(:post, hh("/spends"), params: { envelope_id: @household.piggy.id, amount: "1" })
    assert_response :unprocessable_entity
    api(:post, hh("/spends"), params: { envelope_id: @groceries.id, amount: "1", occurred_at: 2.days.from_now.iso8601 })
    assert_response :bad_request
    assert_equal 1_000, @groceries.reload.balance_cents
  end

  test "spends can be backdated by date or time and carry a receipt photo" do
    cash_in!(@household, { @groceries => 5_000 })
    body = api(:post, hh("/spends"), params: { envelope_id: @groceries.id, amount: "20", occurred_at: "2026-09-03" })
    assert_response :created
    assert_equal Date.new(2026, 9, 3), Time.iso8601(body.dig("data", "entry", "occurred_at")).to_date

    post "/api/v1#{hh("/spends")}", headers: { "Authorization" => "Bearer #{@token}" },
      params: { envelope_id: @groceries.id, amount: "5", receipt: fixture_file_upload("receipt.png", "image/png") }
    assert_response :created
    assert response.parsed_body.dig("data", "entry", "has_receipt")
  end

  test "moves and cash counts" do
    cash_in!(@household, { @groceries => 5_000 })
    body = api(:post, hh("/moves"), params: { from_envelope_id: @groceries.id, to_envelope_id: @household.piggy.id, amount: "10" })
    assert_response :created
    assert_equal "move", body.dig("data", "entry", "kind")
    assert_equal 1_000, @household.piggy.reload.balance_cents

    body = api(:post, hh("/cash_counts"), params: { envelope_id: @groceries.id, counted: "40" })
    assert_response :created
    assert body.dig("data", "cash_count", "matched")
    assert_nil body.dig("data", "entry")

    api(:post, hh("/cash_counts"), params: { envelope_id: @groceries.id, counted: "35" })
    assert_response :unprocessable_entity

    body = api(:post, hh("/cash_counts"), params: { envelope_id: @groceries.id, counted: "35", reason: "lost" })
    assert_response :created
    assert_equal(-500, body.dig("data", "cash_count", "difference_cents"))
    assert_equal "adjustment", body.dig("data", "entry", "kind")
    assert_equal 3_500, body.dig("data", "envelope", "balance_cents")
    assert_ledger_consistent @household
  end

  test "entries: list with filters and pages, show, edit a spend, undo" do
    cash_in!(@household, { @groceries => 10_000, @transport => 1_000 })
    3.times { |i| spend!(@household, @groceries, 100 * (i + 1), note: "Item #{i}") }
    spend!(@household, @transport, 300)

    body = api(:get, hh("/entries"), params: { kind: "spend", per_page: 2 }, as: nil)
    assert_equal 2, body["data"].size
    assert_equal 2, body.dig("meta", "next_page")
    body = api(:get, hh("/entries"), params: { kind: "spend", per_page: 2, page: 2 }, as: nil)
    assert_equal 2, body["data"].size
    assert_nil body.dig("meta", "next_page")

    body = api(:get, hh("/entries"), params: { envelope_id: @transport.id }, as: nil)
    assert_equal %w[spend cash_in], body["data"].map { |e| e["kind"] }

    spend_id = @household.entries.where(kind: "spend").order(:id).first.id
    assert_equal "Item 0", api(:get, hh("/entries/#{spend_id}")).dig("data", "note")

    body = api(:patch, hh("/entries/#{spend_id}"), params: { amount: "2.50", note: "Item zero" })
    assert_response :ok
    new_id = body.dig("data", "entry", "id")
    assert_not_equal spend_id, new_id
    assert_equal [ 250, "Item zero" ], [ body.dig("data", "entry", "spend", "amount_cents"), body.dig("data", "entry", "note") ]

    body = api(:post, hh("/entries/#{new_id}/reverse"))
    assert_response :created
    assert_equal new_id, body.dig("data", "reversed_entry_id")
    assert_match(/\AUndo: /, body.dig("data", "entry", "summary"))

    api(:post, hh("/entries/#{new_id}/reverse"))
    assert_response :unprocessable_entity
    api(:patch, hh("/entries/#{new_id}"), params: { amount: "1" })
    assert_response :unprocessable_entity
    api(:get, hh("/entries"), params: { month: "October" }, as: nil)
    assert_response :bad_request
    assert_ledger_consistent @household
  end

  test "entries: a move's note is corrected in place; the money and the id stay" do
    cash_in!(@household, { @groceries => 10_000, @transport => 1_000 })
    move = Ledger::MoveCash.call(household: @household, user: @user, from_id: @groceries.id, to_id: @transport.id,
      amount_cents: 500, note: "Bus fare")
    balances = [ @groceries.reload.balance_cents, @transport.reload.balance_cents ]

    body = api(:patch, hh("/entries/#{move.id}"), params: { note: "Bus fare, corrected" })
    assert_response :ok
    assert_equal move.id, body.dig("data", "entry", "id")
    assert_equal "Bus fare, corrected", body.dig("data", "entry", "note")
    assert_equal balances, [ @groceries.reload.balance_cents, @transport.reload.balance_cents ]
    assert_equal @user, move.note_edits.sole.user

    api(:patch, hh("/entries/#{move.id}"), params: { amount: "1" })
    assert_response :unprocessable_entity
    assert_equal "invalid", response.parsed_body.dig("error", "code")
    assert_ledger_consistent @household
  end

  test "month summary, members and funding sources" do
    cash_in!(@household, { @groceries => 10_000 })
    spend!(@household, @groceries, 2_500)
    body = api(:get, hh("/month_summary"))
    assert_equal 2_500, body.dig("data", "spent_cents")
    assert_equal 2_500, body.dig("data", "envelopes").find { |e| e["name"] == "Groceries" }["spent_cents"]
    api(:get, hh("/month_summary"), params: { month: "2020-01" }, as: nil)
    assert_response :ok
    assert_equal 0, response.parsed_body.dig("data", "spent_cents")

    members = api(:get, hh("/members"))["data"]
    assert_equal [ [ @user.id, "owner" ] ], members.map { |m| [ m["id"], m["role"] ] }
    assert members.none? { |m| m.key?("email_address") }

    body = api(:post, hh("/funding_sources"), params: { name: "Wise" })
    assert_response :created
    id = body.dig("data", "id")
    assert_includes api(:get, hh("/funding_sources"))["data"].map { |f| f["name"] }, "Wise"
    api(:delete, hh("/funding_sources/#{id}"))
    assert_not_includes api(:get, hh("/funding_sources"))["data"].map { |f| f["name"] }, "Wise"
  end

  test "receipt scans: upload, then confirm the suggested lines or edited ones" do
    cash_in!(@household, { @groceries => 10_000, @transport => 2_000 })
    post "/api/v1#{hh("/receipt_scans")}", headers: { "Authorization" => "Bearer #{@token}" },
      params: { image: fixture_file_upload("receipt.png", "image/png") }
    assert_response :created
    scan_id = response.parsed_body.dig("data", "id")
    assert_equal "reading", response.parsed_body.dig("data", "status")
    assert_enqueued_with(job: Receipts::ReadJob, args: [ scan_id ])

    # Pretend the reader finished.
    scan = @household.receipt_scans.find(scan_id)
    scan.update!(status: "ready", merchant: "Spar", total_cents: 1_750)
    scan.items.create!(name: "Bread", amount_cents: 1_500, envelope_id: @groceries.id, position: 0)
    scan.items.create!(name: "Bus card", amount_cents: 250, envelope_id: @transport.id, position: 1)

    assert_equal [ scan_id ], api(:get, hh("/receipt_scans"))["data"].map { |s| s["id"] }
    body = api(:get, hh("/receipt_scans/#{scan_id}"))
    assert_equal [ "Bread", "Bus card" ], body.dig("data", "lines").map { |l| l["name"] }

    body = api(:post, hh("/receipt_scans/#{scan_id}/confirm"))
    assert_response :created
    assert_equal "confirmed", body.dig("data", "receipt_scan", "status")
    assert_equal [ 1_500, 250 ].sort, body.dig("data", "entries").map { |e| e.dig("spend", "amount_cents") }.sort
    assert_equal 8_500, @groceries.reload.balance_cents

    api(:post, hh("/receipt_scans/#{scan_id}/confirm"))
    assert_response :unprocessable_entity
    assert_ledger_consistent @household
  end

  test "receipt scans: confirm with edited lines, paid from one envelope; discard" do
    cash_in!(@household, { @groceries => 10_000, @transport => 2_000 })
    scan = @household.receipt_scans.new(user: @user, source: "camera", status: "ready", merchant: "Spar")
    scan.pages.attach(io: file_fixture("receipt.png").open, filename: "r.png", content_type: "image/png")
    scan.save!

    body = api(:post, hh("/receipt_scans/#{scan.id}/confirm"), params: {
      paid_from_envelope_id: @groceries.id,
      lines: [ { name: "Milk", amount: "3", envelope_id: @groceries.id }, { name: "Taxi", amount_cents: 500, envelope_id: @transport.id } ]
    })
    assert_response :created
    assert_equal 9_200, @groceries.reload.balance_cents
    assert_equal 2_000, @transport.reload.balance_cents
    assert body.dig("data", "entries").any? { |e| e.dig("spend", "borrowed") }

    other = @household.receipt_scans.new(user: @user, source: "camera", status: "ready")
    other.pages.attach(io: file_fixture("receipt.png").open, filename: "r.png", content_type: "image/png")
    other.save!
    api(:delete, hh("/receipt_scans/#{other.id}"))
    assert_equal "discarded", response.parsed_body.dig("data", "status")
  end

  test "idempotency: a retried spend is recorded once and the first answer replayed" do
    cash_in!(@household, { @groceries => 5_000 })
    headers = { "Idempotency-Key" => "receipt-42-line-1" }
    first = api(:post, hh("/spends"), params: { envelope_id: @groceries.id, amount: "7" }, headers: headers)
    assert_response :created
    second = api(:post, hh("/spends"), params: { envelope_id: @groceries.id, amount: "7" }, headers: headers)
    assert_response :created
    assert_equal "true", response.headers["Idempotent-Replayed"]
    assert_equal first.dig("data", "entry", "id"), second.dig("data", "entry", "id")
    assert_equal 4_300, @groceries.reload.balance_cents

    api(:post, hh("/spends"), params: { envelope_id: @groceries.id, amount: "8" }, headers: headers)
    assert_response :unprocessable_entity
    assert_equal "idempotency_key_reused", response.parsed_body.dig("error", "code")
  end

  test "idempotency: a failed write releases the key; expired keys are reusable" do
    cash_in!(@household, { @groceries => 5_000 })
    headers = { "Idempotency-Key" => "k1" }
    api(:post, hh("/spends"), params: { envelope_id: @groceries.id, amount: "0" }, headers: headers)
    assert_response :unprocessable_entity
    assert_not IdempotencyKey.exists?(key: "k1")

    api(:post, hh("/spends"), params: { envelope_id: @groceries.id, amount: "1" }, headers: headers)
    assert_response :created
    IdempotencyKey.where(key: "k1").update_all(created_at: 2.days.ago)
    api(:post, hh("/spends"), params: { envelope_id: @groceries.id, amount: "1" }, headers: headers)
    assert_response :created
    assert_nil response.headers["Idempotent-Replayed"]
    assert_equal 4_800, @groceries.reload.balance_cents
  end

  test "API writes go through the ledger: partner screens get the live update" do
    cash_in!(@household, { @groceries => 5_000 })
    assert_turbo_stream_broadcasts([ @household, :ledger ]) do
      api(:post, hh("/spends"), params: { envelope_id: @groceries.id, amount: "3" })
    end
  end

  test "token sessions are listed under apps and agents, and revoked from the account screen" do
    sign_in_as @user
    get account_path
    assert_select "#api-tokens", text: /Test agent/

    post api_tokens_path, params: { api_token: { name: "Hermes" } }
    assert_response :created
    token = css_select("#api-tokens input[readonly]").first["value"]
    assert_match(/\Adura_/, token)
    assert_equal "Hermes", Session.find_by_token(token).name

    delete device_path(Session.find_by_token(token))
    assert_redirected_to account_path(anchor: "api-tokens")
    api(:get, "/me", token: token)
    assert_response :unauthorized
  end
end
