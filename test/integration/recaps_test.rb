require "test_helper"

# The recap page, its share-card JSON and the API endpoint: the figures come
# from the signed-in household only, and the card carries no amounts or
# household name unless the person asks for them.
class RecapsTest < ActionDispatch::IntegrationTest
  setup do
    travel_to Time.zone.local(2026, 12, 11, 12)
    @household = create_household(name: "Moyo family")
    @user = owner_of(@household)
    @groceries = env(@household, "Groceries")
    cash_in!(@household, { @groceries => 20_000, @household.piggy => 4_000 }, electronic: 25_000)
    spend!(@household, @groceries, 6_000)
    @household.stamps.create!(key: "first_stuffing", awarded_at: Time.current)
    sign_in_with_household(@user, @household)
  end

  teardown { travel_back }

  test "the recap page shows the month and the year" do
    get recap_path
    assert_response :success
    assert_select "h1", /December 2026 recap/
    assert_select ".kv", text: /Spent\s*\$60\.00/

    get recap_path(year: 2026)
    assert_response :success
    assert_select "h1", /2026 in review/
    assert_select ".kv", text: /Spent\s*\$60\.00/
  end

  test "the share card data hides amounts and the household name unless asked" do
    get card_recap_path
    assert_response :success
    card = response.parsed_body
    assert_not card.key?("cash_in")
    assert_not card.key?("household")
    assert card.key?("spent_share")

    get card_recap_path(amounts: 1, name: 1)
    card = response.parsed_body
    assert_equal "$60.00", card["spent"]
    assert_equal "$250.00", card["cash_in"]
    assert_equal "Moyo family", card["household"]
  end

  test "another household's book is never on the page" do
    other = create_household(name: "Other family")
    cash_in!(other, { env(other, "Groceries") => 99_900 })

    get recap_path
    assert_response :success
    assert_no_match "Other family", response.body
    assert_select ".kv", text: /Came in\s*\$250\.00/
  end

  test "a private pocket's recap stays out of the household's, and has its own" do
    pocket = Users::Pocket.find_or_create_for(@user, like: @household)
    cash_in!(pocket, { pocket.envelopes.find_by!(name: "Spending") => 7_731 })

    get recap_path
    assert_no_match(/\$77\.31/, response.body)
    get card_recap_path
    assert response.parsed_body["top"].none? { |top| top["name"].include?("Spending") }

    get pocket_path
    follow_redirect!
    get recap_path
    assert_response :success
    assert_select ".kv", text: /\$77\.31/
  end

  test "the API answers the same recap, validates the period and refuses another household" do
    token = Session.issue_token!(user: @user, name: "recap test").token
    headers = { "Authorization" => "Bearer #{token}" }

    get "/api/v1/households/#{@household.id}/recap", headers: headers
    assert_response :success
    body = response.parsed_body["data"]
    assert_equal "2026-12", body.dig("period", "label")
    assert_equal 6_000, body["spent_cents"]

    get "/api/v1/households/#{@household.id}/recap", params: { year: 2026 }, headers: headers
    assert_response :success
    assert_equal "2026", response.parsed_body.dig("data", "period", "label")

    get "/api/v1/households/#{@household.id}/recap", params: { month: "2026-13" }, headers: headers
    assert_response :bad_request

    other = create_household(name: "Elsewhere")
    get "/api/v1/households/#{other.id}/recap", headers: headers
    assert_response :not_found
  end
end
