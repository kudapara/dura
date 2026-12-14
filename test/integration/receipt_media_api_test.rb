require "test_helper"

# API v1: several receipt files where receipt upload already existed (spends
# and receipt scans), the new types, modes and errors. See docs/api.md.
class ReceiptMediaApiTest < ActionDispatch::IntegrationTest
  setup do
    @household = create_household(name: "Kitchen")
    @user = owner_of(@household)
    @groceries = env(@household, "Groceries")
    cash_in!(@household, { @groceries => 5_000 })
    @token = Session.issue_token!(user: @user, name: "Test agent").token
  end

  def auth = { "Authorization" => "Bearer #{@token}" }
  def hh(path) = "/api/v1/households/#{@household.id}#{path}"
  def file(name, type) = fixture_file_upload(name, type)

  test "receipt scans: images[] are pages of one receipt by default" do
    post hh("/receipt_scans"), headers: auth, params: { images: [ file("receipt.jpg", "image/jpeg"), file("receipt.pdf", "application/pdf") ] }
    assert_response :created
    data = response.parsed_body["data"]
    assert_equal 2, data["page_count"]
    assert_equal "reading", data["status"]
    assert_equal 1, @household.receipt_scans.count
  end

  test "receipt scans: mode=separate makes one scan per file and returns a list" do
    post hh("/receipt_scans"), headers: auth,
      params: { images: [ file("receipt.png", "image/png"), file("receipt.webp", "image/webp") ], mode: "separate" }
    assert_response :created
    data = response.parsed_body["data"]
    assert_equal 2, data.size
    assert_equal [ 1, 1 ], data.map { it["page_count"] }
  end

  test "receipt scans: the old single `image` still works" do
    post hh("/receipt_scans"), headers: auth, params: { image: file("receipt.png", "image/png") }
    assert_response :created
    assert_equal 1, response.parsed_body.dig("data", "page_count")
  end

  test "receipt scans: spoofed type, bad mode, too many pages and the daily cap" do
    post hh("/receipt_scans"), headers: auth, params: { images: [ file("notes.txt", "image/png") ] }
    assert_response :unprocessable_entity
    assert_equal "invalid_file", response.parsed_body.dig("error", "code")

    post hh("/receipt_scans"), headers: auth, params: { images: [ file("receipt.png", "image/png") ], mode: "both" }
    assert_response :bad_request

    post hh("/receipt_scans"), headers: auth, params: { images: Array.new(Receipts::Media::MAX_PAGES + 1) { file("receipt.png", "image/png") } }
    assert_response :unprocessable_entity
    assert_match "up to #{Receipts::Media::MAX_PAGES} pages", response.parsed_body.dig("error", "message")

    (ReceiptScan::DAILY_LIMIT - 1).times { @household.receipt_scans.create!(user: @user, source: "camera", status: "ready", email_text: "x") }
    post hh("/receipt_scans"), headers: auth,
      params: { images: [ file("receipt.png", "image/png"), file("receipt.jpg", "image/jpeg") ], mode: "separate" }
    assert_response :too_many_requests
    post hh("/receipt_scans"), headers: auth, params: { images: [ file("receipt.png", "image/png"), file("receipt.jpg", "image/jpeg") ] }
    assert_response :created, "two pages of one receipt are one scan"
  end

  test "spends: receipts[] carry several files; receipt_count says how many" do
    post hh("/spends"), headers: auth, params: {
      envelope_id: @groceries.id, amount: "5",
      receipts: [ file("receipt.png", "image/png"), file("receipt.pdf", "application/pdf") ], receipt: file("receipt.jpg", "image/jpeg")
    }
    assert_response :created
    entry = response.parsed_body.dig("data", "entry")
    assert entry["has_receipt"]
    assert_equal 3, entry["receipt_count"]
  end

  test "spends: a non-file receipt or a spoofed one is refused" do
    post hh("/spends"), headers: auth, params: { envelope_id: @groceries.id, amount: "5", receipts: [ "not-a-file" ] }
    assert_response :bad_request
    post hh("/spends"), headers: auth, params: { envelope_id: @groceries.id, amount: "5", receipts: [ file("notes.txt", "image/png") ] }
    assert_response :unprocessable_entity
    assert_equal 1, @household.entries.count, "nothing recorded"
  end

  test "tenancy: another household's token can't upload into this household" do
    other = create_household(name: "Other")
    token = Session.issue_token!(user: owner_of(other), name: "x").token
    post hh("/receipt_scans"), headers: { "Authorization" => "Bearer #{token}" }, params: { images: [ file("receipt.png", "image/png") ] }
    assert_response :not_found
    assert_equal 0, @household.receipt_scans.count
  end
end
