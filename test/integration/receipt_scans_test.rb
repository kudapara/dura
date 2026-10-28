require "test_helper"

# Receipt scanning: read (stubbed model) -> review -> confirm. The ledger is
# only touched on confirm.
class ReceiptScansTest < ActionDispatch::IntegrationTest
  setup do
    @household = create_household
    @user = give_ai_consent!(owner_of(@household))
    @groceries = env(@household, "Groceries")
    @transport = env(@household, "Transport")
    @airtime = env(@household, "Airtime & data")
    cash_in!(@household, { @groceries => 10_000, @transport => 3_000, @airtime => 2_000 })
    sign_in_as @user
  end

  def photo
    fixture_file_upload("receipt.png", "image/png")
  end

  def with_reader_returning(data, tokens: 120)
    original = Receipts::Reader.instance_method(:read)
    configured = Receipts.method(:configured?)
    Receipts.define_singleton_method(:configured?) { true }
    Receipts::Reader.define_method(:read) { [ data, tokens ] }
    yield
  ensure
    Receipts::Reader.define_method(:read, original)
    Receipts.define_singleton_method(:configured?, configured)
  end

  def receipt_data
    {
      "is_receipt" => true, "merchant" => "OK Mart", "date" => @household.today.iso8601, "currency" => "USD", "total" => 9.7,
      "items" => [
        { "name" => "Bread", "amount" => 1.2, "envelope" => "Groceries" },
        { "name" => "Cooking oil 2L", "amount" => 4.5, "envelope" => "Groceries" },
        { "name" => "Econet airtime", "amount" => 3, "envelope" => "Airtime & data" },
        { "name" => "Carrier bag", "amount" => 1, "envelope" => "none" }
      ]
    }
  end

  def read_scan!(data = receipt_data)
    post receipt_scans_path, params: { image: photo }
    scan = @household.receipt_scans.last
    with_reader_returning(data) { perform_enqueued_jobs(only: Receipts::ReadJob) }
    scan.reload
  end

  def lines_for(scan, overrides = {})
    scan.items.each_with_index.to_h do |item, i|
      [ i.to_s, { name: item.name, amount: Money.to_input(item.amount_cents), envelope_id: item.envelope_id.to_s }.merge(overrides.fetch(i, {})) ]
    end
  end

  test "camera upload creates a scan, reads it, and deducts nothing" do
    before = balances(@household)
    post receipt_scans_path, params: { image: photo }
    scan = @household.receipt_scans.last
    assert_redirected_to receipt_scan_path(scan)
    assert_equal "camera", scan.source
    assert scan.reading?
    assert_enqueued_with(job: Receipts::ReadJob, args: [ scan.id ])

    with_reader_returning(receipt_data) { perform_enqueued_jobs(only: Receipts::ReadJob) }
    scan.reload
    assert scan.ready?
    assert_equal "OK Mart", scan.merchant
    assert_equal [ "Bread", "Cooking oil 2L", "Econet airtime", "Carrier bag" ], scan.items.map(&:name)
    assert_equal [ 120, 450, 300, 100 ], scan.items.map(&:amount_cents)
    assert_equal [ @groceries.id, @groceries.id, @airtime.id, nil ], scan.items.map(&:envelope_id)
    assert_equal before, balances(@household), "reading must not move money"

    get receipt_scan_path(scan)
    assert_response :success
    assert_select "select[name='receipt[lines][0][envelope_id]'] option[selected][value='#{@groceries.id}']"
    assert_select "select[name='receipt[lines][3][envelope_id]'] option[selected]", count: 0
    assert_select "button[type=submit]", text: "Confirm"
  end

  test "JSON upload (the header button) answers with the review URL" do
    post receipt_scans_path, params: { image: photo }, as: :multipart_form, headers: { "Accept" => "application/json" }
    assert_response :created
    assert_equal receipt_scan_path(@household.receipt_scans.last), response.parsed_body["url"]
  end

  test "confirming records one spend per envelope with the corrections the person made" do
    scan = read_scan!
    # Move the oil to Transport (a person correcting the model) and keep the bag skipped.
    patch receipt_scan_path(scan), params: { receipt: { lines: lines_for(scan, 1 => { envelope_id: @transport.id.to_s }) } }
    assert_redirected_to root_path

    scan.reload
    assert scan.confirmed?
    spends = scan.spends.includes(:budget_envelope).order(:id)
    assert_equal({ "Groceries" => 120, "Transport" => 450, "Airtime & data" => 300 }, spends.to_h { |s| [ s.budget_envelope.name, s.amount_cents ] })
    assert_equal({ "Groceries" => 9_880, "Transport" => 2_550, "Airtime & data" => 1_700 }, balances(@household).slice("Groceries", "Transport", "Airtime & data"))
    assert_match "OK Mart: Bread", spends.first.entry.note
    assert_equal @transport.id, scan.items.find_by(name: "Cooking oil 2L").envelope_id, "the correction is kept as a hint"
    assert_ledger_consistent(@household)
  end

  test "paying with one envelope's cash lends to the others" do
    scan = read_scan!
    patch receipt_scan_path(scan), params: { receipt: { lines: lines_for(scan), paid_with: @groceries.id } }
    assert_equal({ "Groceries" => 10_000 - 870, "Airtime & data" => 2_000 }, balances(@household).slice("Groceries", "Airtime & data"))
    assert scan.spends.all? { |s| s.cash_envelope_id == @groceries.id }
    assert_ledger_consistent(@household)
  end

  test "confirming twice records it once" do
    scan = read_scan!
    patch receipt_scan_path(scan), params: { receipt: { lines: lines_for(scan) } }
    patch receipt_scan_path(scan), params: { receipt: { lines: lines_for(scan) } }
    assert_response :unprocessable_entity
    assert_equal 2, scan.reload.spends.count
  end

  test "every line skipped is refused and nothing is deducted" do
    scan = read_scan!
    before = balances(@household)
    lines = lines_for(scan).transform_values { |l| l.merge(envelope_id: "") }
    patch receipt_scan_path(scan), params: { receipt: { lines: lines } }
    assert_response :unprocessable_entity
    assert_select ".err", text: /Pick an envelope/
    assert_equal before, balances(@household)
    assert scan.reload.ready?
  end

  test "an envelope from another household is refused" do
    scan = read_scan!
    other = create_household(name: "Other")
    patch receipt_scan_path(scan), params: { receipt: { lines: lines_for(scan, 0 => { envelope_id: env(other, "Groceries").id.to_s }) } }
    assert_response :unprocessable_entity
    assert_equal 0, scan.reload.spends.count
  end

  test "not a receipt fails softly and can be filled in by hand" do
    scan = read_scan!({ "is_receipt" => false, "merchant" => "", "date" => "", "currency" => "", "total" => 0, "items" => [] })
    assert scan.failed?
    get receipt_scan_path(scan)
    assert_select ".note.warn", text: /doesn't look like a receipt/
    patch receipt_scan_path(scan), params: { receipt: { lines: { "0" => { name: "Tomatoes", amount: "2.5", envelope_id: @groceries.id } } } }
    assert_redirected_to root_path
    assert_equal 9_750, balances(@household)["Groceries"]
  end

  test "reading is skipped when no model is configured" do
    post receipt_scans_path, params: { image: photo }
    scan = @household.receipt_scans.last
    configured = Receipts.method(:configured?)
    Receipts.define_singleton_method(:configured?) { false }
    perform_enqueued_jobs(only: Receipts::ReadJob)
    assert scan.reload.failed?
  ensure
    Receipts.define_singleton_method(:configured?, configured)
  end

  test "the schema only allows this household's envelopes" do
    scan = @household.receipt_scans.create!(user: @user, source: "camera", email_text: "x")
    enum = Receipts::Reader.new(scan).schema.dig(:schema, :properties, :items, :items, :properties, :envelope, :enum)
    assert_includes enum, "Groceries"
    assert_includes enum, "none"
    assert_not_includes enum, "Emergency fund", "the piggy bank is not spendable"
  end

  test "discarding deducts nothing and leaves the to-check strip" do
    scan = read_scan!
    get root_path
    assert_select "#receipt_inbox .scan-chip", 1
    delete receipt_scan_path(scan)
    assert scan.reload.discarded?
    get root_path
    assert_select "#receipt_inbox .scan-chip", 0
  end

  test "non-image uploads are refused" do
    post receipt_scans_path, params: { image: fixture_file_upload("notes.txt", "text/plain") }
    assert_redirected_to root_path
    assert_equal 0, @household.receipt_scans.count
  end

  test "another household cannot see, image or confirm the scan" do
    scan = read_scan!
    sign_in_as owner_of(create_household(name: "Other"))
    get receipt_scan_path(scan)
    assert_response :not_found
    get image_receipt_scan_path(scan)
    assert_response :not_found
    patch receipt_scan_path(scan), params: { receipt: { lines: { "0" => { name: "X", amount: "1", envelope_id: @groceries.id } } } }
    assert_response :not_found
    assert scan.reload.ready?
  end

  test "the scan photo is served only via a short-lived signed redirect" do
    scan = read_scan!
    get image_receipt_scan_path(scan)
    assert_response :redirect
    assert_equal "private, no-store", response.headers["Cache-Control"]
  end

  test "an emailed receipt gets a reply with the review link once read" do
    scan = @household.receipt_scans.create!(user: @user, source: "email", email_text: "OK Mart Bread 1.20")
    assert_enqueued_emails 1 do
      with_reader_returning(receipt_data) { Receipts::ReadJob.perform_now(scan.id) }
    end
    ActionMailer::Base.deliveries.clear
    perform_enqueued_jobs
    mail = ActionMailer::Base.deliveries.last
    assert_equal [ @user.email_address ], mail.to
    assert_equal "OK Mart is ready to confirm", mail.subject
    assert_match receipt_scan_url(scan, host: "example.com"), mail.text_part.decoded
  end

  test "sending a receipt to the coach answers in the thread" do
    post receipt_scans_path, params: { image: photo, source: "coach" }, headers: { "Accept" => "text/vnd.turbo-stream.html" }
    assert_response :success
    assert_equal "text/vnd.turbo-stream.html", response.media_type
    scan = @household.receipt_scans.last
    assert_equal "coach", scan.source
    reply = CoachMessage.find_by!(receipt_scan: scan, role: "assistant")
    assert_equal "pending", reply.status

    with_reader_returning(receipt_data) { perform_enqueued_jobs(only: Receipts::ReadJob) }
    reply.reload
    assert_equal "done", reply.status
    assert_match "I read OK Mart: 4 lines, $9.70", reply.content
    assert_match "Nothing is deducted until you confirm", reply.content

    get coach_path
    assert_select "#coach_message_#{reply.id} a[href='#{receipt_scan_path(scan)}']", text: /Check and confirm/
  end
end
