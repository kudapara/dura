require "test_helper"

# The API side of private pockets: `private` on households, the allowance
# endpoint (with Idempotency-Key) and the partner's view (404, never a hint).
class PrivatePocketApiTest < ActionDispatch::IntegrationTest
  setup do
    @household = create_household(name: "Kuda & family")
    @kuda = owner_of(@household)
    @rudo = create_user("Rudo")
    @household.memberships.create!(user: @rudo, role: "member")
    @fun = env(@household, "Transport")
    cash_in!(@household, { @fun => 5_000 })
    @kuda_token = Session.issue_token!(user: @kuda, name: "Kuda agent").token
    @rudo_token = Session.issue_token!(user: @rudo, name: "Rudo agent").token
  end

  def api(method, path, params: nil, token: @rudo_token, headers: {})
    send(method, "/api/v1#{path}", params: params, headers: headers.merge("Authorization" => "Bearer #{token}"), as: params && :json)
    response.parsed_body
  end

  def allowances_path = "/households/#{@household.id}/allowances"

  test "POST allowances pays the member and answers with the household side only" do
    body = api(:post, allowances_path, params: { member_id: @kuda.id, amount: "25", envelope_id: @fun.id, note: "October" })
    assert_response :created
    data = body["data"]
    assert_equal "spend", data.dig("entry", "kind")
    assert_equal "allowance", data.dig("entry", "spend", "category")
    assert_equal "Spent $25.00 from Transport: Allowance → Kuda: October", data.dig("entry", "summary")
    assert_equal [ [ @fun.id, 2_500 ] ], data["envelopes"].map { |e| [ e["id"], e["balance_cents"] ] }
    assert_equal({ "member_id" => @kuda.id, "first_name" => "Kuda", "amount_cents" => 2_500, "amount" => "$25.00" }, data["allowance"])
    [ "Spending", "pocket", "Private" ].each { |word| assert_no_match word, response.body }

    pocket = @kuda.reload.pocket
    assert_equal 2_500, env(pocket, "Spending").balance_cents
  end

  test "Idempotency-Key replays instead of paying twice" do
    headers = { "Idempotency-Key" => "allowance-2026-10-kuda" }
    params = { member_id: @kuda.id, amount_cents: 2_500, envelope_id: @fun.id }
    first = api(:post, allowances_path, params: params, headers: headers)
    assert_response :created
    second = api(:post, allowances_path, params: params, headers: headers)
    assert_response :created
    assert_equal "true", response.headers["Idempotent-Replayed"]
    assert_equal first, second
    assert_equal 1, AllowanceTransfer.count
    assert_equal 2_500, @fun.reload.balance_cents
  end

  test "a non-member is a 404 and a bad amount a 400; nothing is written" do
    stranger = create_user("Tendai")
    api(:post, allowances_path, params: { member_id: stranger.id, amount: "5", envelope_id: @fun.id })
    assert_response :not_found
    api(:post, allowances_path, params: { member_id: @kuda.id, amount: "lots", envelope_id: @fun.id })
    assert_response :bad_request
    api(:post, allowances_path, params: { member_id: @kuda.id, envelope_id: @fun.id })
    assert_response :bad_request
    assert_empty AllowanceTransfer.all
    assert_nil stranger.reload.pocket
  end

  test "the sample household can't pay allowances over the API (404, no pocket)" do
    demo = Households::DemoBuilder.call(user: @kuda)
    envelope = demo.envelopes.spendable.ordered.first
    api(:post, "/households/#{demo.id}/allowances", params: { member_id: @kuda.id, amount: "5", envelope_id: envelope.id },
      token: @kuda_token)
    assert_response :not_found
    assert_nil @kuda.reload.pocket
    assert_empty AllowanceTransfer.all
  end

  test "undo through the API reverses both sides" do
    entry_id = api(:post, allowances_path, params: { member_id: @kuda.id, amount: "25", envelope_id: @fun.id }).dig("data", "entry", "id")
    api(:post, "/households/#{@household.id}/entries/#{entry_id}/reverse")
    assert_response :created
    assert_equal 0, env(@kuda.reload.pocket, "Spending").balance_cents

    api(:patch, "/households/#{@household.id}/entries/#{entry_id}", params: { amount: "1" })
    assert_response :unprocessable_entity
  end

  test "households index and show mark the owner's pocket private; the partner never sees it" do
    api(:post, allowances_path, params: { member_id: @kuda.id, amount: "25", envelope_id: @fun.id })
    pocket = @kuda.reload.pocket

    list = api(:get, "/households", token: @kuda_token)["data"]
    assert_equal [ [ @household.id, false ], [ pocket.id, true ] ], list.map { |h| [ h["id"], h["private"] ] }
    assert_equal true, api(:get, "/households/#{pocket.id}", token: @kuda_token).dig("data", "private")
    assert_equal true, api(:get, "/me", token: @kuda_token)["data"]["households"].last["private"]
    assert_equal false, api(:get, "/households/#{@household.id}", token: @kuda_token).dig("data", "private")

    assert_equal [ @household.id ], api(:get, "/households")["data"].map { |h| h["id"] }
    assert_equal [ @household.id ], api(:get, "/me")["data"]["households"].map { |h| h["id"] }
    [ "", "/envelopes", "/entries", "/members", "/month_summary" ].each do |path|
      api(:get, "/households/#{pocket.id}#{path}")
      assert_response :not_found, "#{path} leaked"
      assert_equal "not_found", response.parsed_body.dig("error", "code")
    end
    api(:post, "/households/#{pocket.id}/spends", params: { envelope_id: env(pocket, "Spending").id, amount: "1" })
    assert_response :not_found
  end

  test "the owner can record in the pocket over the API, but not manage members or pay allowances from it" do
    pocket = Users::Pocket.find_or_create_for(@kuda, like: @household)
    spending = env(pocket, "Spending")
    api(:post, "/households/#{pocket.id}/cash_ins", params: { cash: "10", splits: { spending.id => "10" } }, token: @kuda_token)
    assert_response :created

    api(:get, "/households/#{pocket.id}/members", token: @kuda_token)
    assert_response :not_found
    api(:post, "/households/#{pocket.id}/allowances", params: { member_id: @kuda.id, amount: "1", envelope_id: spending.id }, token: @kuda_token)
    assert_response :not_found
  end

  test "the pocket can't undo the allowance's cash-in on its own" do
    api(:post, allowances_path, params: { member_id: @kuda.id, amount: "25", envelope_id: @fun.id })
    pocket = @kuda.reload.pocket
    body = api(:post, "/households/#{pocket.id}/entries/#{pocket.entries.sole.id}/reverse", token: @kuda_token)
    assert_response :unprocessable_entity
    assert_equal "This allowance came from Kuda & family. Undo it there.", body.dig("error", "message")
  end
end
