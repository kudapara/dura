require "test_helper"

# Who's put in toward a goal, end to end: the sheet, the feed form's "Put in
# by", the API's goal_contributions and attributed_to_member_id, tenancy, and
# nothing to split for one person or a private pocket.
class GoalContributionsTest < ActionDispatch::IntegrationTest
  setup do
    @kuda = create_user("Kuda")
    @household = create_household(user: @kuda, name: "Moyo family", goal_cents: 100_000)
    @rudo = create_user("Rudo")
    @household.memberships.create!(user: @rudo, role: "member")
    @piggy = @household.piggy
    @groceries = env(@household, "Groceries")
    cash_in!(@household, { @groceries => 100_000 })
    @token = Session.issue_token!(user: @kuda, name: "Goals agent").token
  end

  def api(method, path, params: nil, headers: {})
    send(method, "/api/v1#{path}", params: params, headers: headers.merge("Authorization" => "Bearer #{@token}"), as: :json)
    response.parsed_body
  end

  def hh(path = "", household = @household) = "/households/#{household.id}#{path}"

  def move!(cents, user:, **opts)
    Ledger::MoveCash.call(household: @household, user: user, from_id: @groceries.id, to_id: @piggy.id, amount_cents: cents, **opts)
  end

  test "web: the piggy sheet shows who's put in, with a text equivalent of the split bar" do
    move!(30_000, user: @kuda)
    move!(10_000, user: @rudo)
    sign_in_with_household(@kuda, @household)
    get piggy_path
    assert_response :success
    assert_select ".goal-who h3", "Who's put in"
    assert_select ".goal-who li", 2
    assert_select ".goal-who li", text: /Kuda\s+\$300\.00/
    assert_select ".goal-who li", text: /Rudo\s+\$100\.00/
    assert_select ".goalbar.split[role=img][aria-label=?]", "40% saved: Kuda $300.00, Rudo $100.00"
    assert_select ".goalbar.split i", 2
    assert_match "$600.00 still to save", response.body
  end

  test "web: feeding the piggy for your partner counts for them" do
    sign_in_with_household(@kuda, @household)
    get feed_piggy_path
    assert_select "select#move_attributed_to_id option", 2
    post envelope_moves_path(@piggy), params: { move: { from_id: @groceries.id, to_id: @piggy.id, amount: "25", attributed_to_id: @rudo.id } }
    entry = @household.entries.order(:id).last
    assert_equal @rudo.id, entry.attributed_to_id
    assert_equal @kuda.id, entry.created_by_id
    get piggy_path
    assert_select ".goal-who li", text: /Rudo\s+\$25\.00/
  end

  test "web: crediting someone outside the household is refused and writes nothing" do
    outsider = create_user("Tendai")
    create_household(user: outsider)
    sign_in_with_household(@kuda, @household)
    assert_no_difference -> { @household.entries.count } do
      post envelope_moves_path(@piggy), params: { move: { from_id: @groceries.id, to_id: @piggy.id, amount: "25", attributed_to_id: outsider.id } }
    end
    assert_response :unprocessable_entity
  end

  test "web: a one-person household sees the goal but no breakdown" do
    solo_user = create_user("Chipo")
    solo = create_household(user: solo_user)
    sign_in_with_household(solo_user, solo)
    get piggy_path
    assert_response :success
    assert_select ".goal"
    assert_select ".goal-who", 0
    get feed_piggy_path
    assert_select "select#move_attributed_to_id", 0
  end

  test "web: a private pocket has nothing to split" do
    pocket = Users::Pocket.find_or_create_for(@kuda, like: @household)
    sign_in_with_household(@kuda, pocket)
    get piggy_path
    assert_response :success
    assert_select ".goal"
    assert_select ".goal-who", 0
  end

  test "api: goal_contributions on the envelope, and a move recorded for another member" do
    data = api(:post, hh("/moves"), params: { from_envelope_id: @groceries.id, to_envelope_id: @piggy.id, amount: "40",
      attributed_to_member_id: @rudo.id }, headers: { "Idempotency-Key" => "contrib-1" })["data"]
    assert_equal({ "id" => @rudo.id, "first_name" => "Rudo" }, data.dig("entry", "attributed_to"))

    piggy = api(:get, hh("/envelopes/#{@piggy.id}"))["data"]
    c = piggy["goal_contributions"]
    assert_equal @household.today.iso8601, c["counted_since"]
    assert_equal [ [ "Kuda", 0 ], [ "Rudo", 4_000 ] ], c["members"].map { |m| [ m["first_name"], m["amount_cents"] ] }
    assert_equal "$40.00", c["members"].last["amount"]
    assert c["members"].all? { |m| m["current_member"] && m["color"].match?(/\A#\h{6}\z/) }
    assert_equal 0, c["spent_cents"]
    assert piggy.key?("goal_projected_month")

    row = api(:get, hh)["data"]["envelopes"].find { |e| e["id"] == @piggy.id }
    assert_equal 4_000, row.dig("goal_contributions", "members").sum { |m| m["amount_cents"] }
  end

  test "api: crediting someone outside the household is refused" do
    outsider = create_user("Tendai")
    create_household(user: outsider)
    api(:post, hh("/moves"), params: { from_envelope_id: @groceries.id, to_envelope_id: @piggy.id, amount: "40",
      attributed_to_member_id: outsider.id })
    assert_response :unprocessable_entity
    assert_equal 0, @piggy.reload.balance_cents
  end

  test "api: another household's goal is a 404" do
    other = create_household(user: create_user("Farai"))
    api(:get, hh("/envelopes/#{other.piggy.id}"))
    assert_response :not_found
    api(:get, hh("/envelopes/#{other.piggy.id}", other))
    assert_response :not_found
  end

  test "api: one-member households get null goal_contributions" do
    solo_user = create_user("Chipo")
    solo = create_household(user: solo_user)
    token = Session.issue_token!(user: solo_user, name: "Solo").token
    get "/api/v1#{hh("/envelopes/#{solo.piggy.id}", solo)}", headers: { "Authorization" => "Bearer #{token}" }
    assert_response :success
    assert response.parsed_body["data"].key?("goal_contributions")
    assert_nil response.parsed_body.dig("data", "goal_contributions")
  end
end
