require "test_helper"

# Receipts in several files: pages of one receipt or separate receipts, new
# types (WebP, HEIC/HEIF, PDF), a gallery of files on a spend, the daily cap,
# and tenancy for all of it. The model is never called (jobs are only
# enqueued here; reading is covered in Receipts::ReaderTest).
class ReceiptMediaTest < ActionDispatch::IntegrationTest
  setup do
    @household = create_household
    @user = owner_of(@household)
    @groceries = env(@household, "Groceries")
    cash_in!(@household, { @groceries => 10_000 })
    sign_in_as @user
  end

  def direct(name = "receipt.png", claimed = "image/png")
    ActiveStorage::Blob.create_and_upload!(io: file_fixture(name).open, filename: name, content_type: claimed, identify: false)
  end

  def json = { "Accept" => "application/json" }

  # --- Scans -----------------------------------------------------------

  test "several direct uploads as pages make one scan with every page, counted once" do
    ids = [ direct("receipt.jpg", "image/jpeg"), direct("receipt.webp", "image/webp"), direct("receipt.pdf", "application/pdf") ].map(&:signed_id)
    assert_difference -> { @household.receipt_scans.count }, 1 do
      post receipt_scans_path, params: { signed_ids: ids, mode: "pages" }, headers: json
    end
    assert_response :created
    scan = @household.receipt_scans.last
    assert_equal receipt_scan_path(scan), response.parsed_body["url"]
    assert_equal %w[image/jpeg image/webp application/pdf], scan.pages_attachments.order(:id).map { it.blob.content_type }
    assert_enqueued_jobs 1, only: Receipts::ReadJob
    assert_equal ReceiptScan::DAILY_LIMIT - 1, ReceiptScan.left_today(@household)

    get receipt_scan_path(scan)
    assert_response :success
    assert_select ".scan-pages.many .scan-img", 3
    assert_select ".note", text: "3 pages, read together as one receipt."
  end

  test "separate mode makes one scan per file and sends the person to the table" do
    ids = [ direct, direct("receipt.jpg", "image/jpeg") ].map(&:signed_id)
    assert_difference -> { @household.receipt_scans.count }, 2 do
      post receipt_scans_path, params: { signed_ids: ids, mode: "separate" }, headers: json
    end
    assert_equal root_path, response.parsed_body["url"]
    assert_equal 2, response.parsed_body["count"]
    assert(@household.receipt_scans.all? { it.page_count == 1 })
    assert_enqueued_jobs 2, only: Receipts::ReadJob
  end

  test "the no-JS form posts files as images[]; one file is one receipt" do
    post receipt_scans_path, params: { images: [ fixture_file_upload("receipt.png", "image/png") ] }
    scan = @household.receipt_scans.last
    assert_redirected_to receipt_scan_path(scan)
    assert_equal 1, scan.page_count

    post receipt_scans_path, params: { images: [ fixture_file_upload("receipt.png", "image/png"), fixture_file_upload("receipt.jpg", "image/jpeg") ], mode: "separate" }
    assert_redirected_to root_path
    assert_match "Reading 2 receipts", flash[:notice]
  end

  test "more pages than a receipt takes are refused" do
    ids = Array.new(Receipts::Media::MAX_PAGES + 1) { direct.signed_id }
    assert_no_difference -> { ReceiptScan.count } do
      post receipt_scans_path, params: { signed_ids: ids, mode: "pages" }, headers: json
    end
    assert_response :unprocessable_entity
    assert_match "up to #{Receipts::Media::MAX_PAGES} pages", response.parsed_body["error"]
  end

  test "a spoofed file is refused by its bytes, nothing is created" do
    assert_no_difference -> { ReceiptScan.count } do
      post receipt_scans_path, params: { signed_ids: [ direct("notes.txt", "image/jpeg").signed_id ] }, headers: json
    end
    assert_response :unprocessable_entity
    assert_match "isn't a photo", response.parsed_body["error"]
  end

  test "HEIF is accepted and shown as a converted image" do
    post receipt_scans_path, params: { signed_ids: [ direct("receipt.heif", "image/heif").signed_id ] }, headers: json
    assert_response :created
    scan = @household.receipt_scans.last
    get image_receipt_scan_path(scan)
    assert_response :redirect
    assert_match %r{/rails/active_storage/disk/}, response.location
    variant_blob = ActiveStorage::Blob.order(:id).last
    assert_equal "image/webp", variant_blob.content_type, "HEIF pages are served as WebP"
  end

  test "daily cap: a multi-page receipt counts once; separate receipts count each" do
    (ReceiptScan::DAILY_LIMIT - 2).times do
      @household.receipt_scans.create!(user: @user, source: "camera", status: "ready", email_text: "x")
    end
    post receipt_scans_path, params: { signed_ids: Array.new(3) { direct.signed_id }, mode: "separate" }, headers: json
    assert_response :unprocessable_entity
    assert_match "You can read 2 more receipts today", response.parsed_body["error"]

    post receipt_scans_path, params: { signed_ids: Array.new(3) { direct.signed_id }, mode: "pages" }, headers: json
    assert_response :created
    assert_equal 1, ReceiptScan.left_today(@household)
  end

  test "the coach always gets one receipt, whatever the file count" do
    give_ai_consent!(@user)
    post receipt_scans_path, params: { signed_ids: [ direct.signed_id, direct.signed_id ], mode: "separate", source: "coach" },
      headers: { "Accept" => "text/vnd.turbo-stream.html" }
    assert_response :success
    assert_equal 1, @household.receipt_scans.count
    assert_equal 2, @household.receipt_scans.last.page_count
  end

  test "tenancy: another household's upload, scan and page are out of reach" do
    other = create_household(name: "Other")
    theirs = other.receipt_scans.create!(user: owner_of(other), source: "camera", status: "ready", pages: [ direct ])

    # Their attached blob can't be reused through its signed id.
    post receipt_scans_path, params: { signed_ids: [ theirs.pages.first.blob.signed_id ] }, headers: json
    assert_response :unprocessable_entity
    assert_match "already used", response.parsed_body["error"]

    mine = @household.receipt_scans.create!(user: @user, source: "camera", status: "ready", pages: [ direct ])
    get image_receipt_scan_path(theirs)
    assert_response :not_found
    get image_receipt_scan_path(mine, page: theirs.pages_attachments.first.id)
    assert_response :not_found
  end

  # --- Spends ----------------------------------------------------------

  test "a spend carries several receipt files, shown as a gallery" do
    ids = [ direct, direct("receipt.pdf", "application/pdf") ].map(&:signed_id)
    post envelope_spends_path(@groceries), params: { spend: { amount: "5", receipt_signed_ids: ids } }
    entry = @household.entries.find_by!(kind: "spend")
    assert_equal %w[image/png application/pdf], entry.receipts_attachments.order(:id).map { it.blob.content_type }

    get entry_path(entry)
    assert_select ".gallery li", 2
    assert_select ".gallery .g-pdf", 1
    assert_select ".gallery form.button_to", 2, "removable while the spend can be edited"

    get entries_path
    assert_select ".erow .rc[aria-label=?]", "Has a receipt"

    pdf = entry.receipts_attachments.order(:id).last
    get receipt_path(entry, file: pdf.id, variant: "thumb")
    assert_response :redirect
    assert_match "receipt.pdf", response.location, "a PDF is served as it is"
  end

  test "the spend sheet offers the camera and an upload, and never forces the camera on the upload" do
    get new_envelope_spend_path(@groceries)
    assert_select "button", text: "Take a photo"
    assert_select "button", text: /Upload/
    assert_select "input[type=file][capture]", 1
    assert_select "input[type=file][multiple]:not([capture])[accept*='application/pdf'][accept*='image/heic']", 1
  end

  test "every scan entry point offers both ways in" do
    get root_path
    assert_select ".scan-menu .scan-opt", text: /Take a photo/
    assert_select ".scan-menu .scan-opt", text: /Upload/
    assert_select ".scan-pick input[type=file][capture]"
    assert_select ".scan-pick input[type=file][multiple]:not([capture])"
    get new_receipt_scan_path
    assert_select "#scan-new button", text: "Take a photo"
    assert_select "#scan-new [data-scan-target=drop]"
  end

  test "receipts can be added and removed while the spend can be edited, by any member" do
    entry = spend!(@household, @groceries, 500, receipt: direct.signed_id)
    partner = add_partner(@household)
    sign_in_as partner

    post entry_receipts_path(entry), params: { signed_ids: [ direct("receipt.jpg", "image/jpeg").signed_id ] }
    assert_redirected_to entry_path(entry)
    assert_equal 2, entry.reload.receipts.count

    first = entry.receipts_attachments.order(:id).first
    blob = first.blob
    delete entry_receipt_path(entry, first)
    assert_redirected_to entry_path(entry)
    assert_equal 1, entry.reload.receipts.count
    assert_enqueued_with(job: ActiveStorage::PurgeJob, args: [ blob ])
  end

  test "adding beyond the limit, or to an undone spend, is refused" do
    entry = spend!(@household, @groceries, 500, receipts: Array.new(Receipts::Media::MAX_PAGES) { direct.signed_id })
    post entry_receipts_path(entry), params: { signed_ids: [ direct.signed_id ] }, headers: json
    assert_response :unprocessable_entity
    assert_match "up to #{Receipts::Media::MAX_PAGES}", response.parsed_body["error"]

    Ledger::Reverse.call(household: @household, user: @user, entry_id: entry.id)
    delete entry_receipt_path(entry, entry.receipts_attachments.first), headers: json
    assert_response :unprocessable_entity
    assert_equal Receipts::Media::MAX_PAGES, entry.reload.receipts.count
    get entry_path(entry)
    assert_select ".gallery form.button_to", 0
  end

  test "revising a spend keeps its receipts; removing one from the new entry keeps the undone original's file" do
    entry = spend!(@household, @groceries, 500, receipts: [ direct.signed_id, direct("receipt.jpg", "image/jpeg").signed_id ])
    patch entry_path(entry), params: { entry: { amount: "6", note: "" } }
    revised = @household.entries.live.find_by!(kind: "spend")
    assert_not_equal entry.id, revised.id
    assert_equal entry.receipts.blobs.map(&:id).sort, revised.receipts.blobs.map(&:id).sort

    attachment = revised.receipts_attachments.first
    blob = attachment.blob
    perform_enqueued_jobs { delete entry_receipt_path(revised, attachment) }
    assert_equal 1, revised.reload.receipts.count
    assert_equal 2, entry.reload.receipts.count
    assert ActiveStorage::Blob.exists?(blob.id)
    assert ActiveStorage::Blob.service.exist?(blob.key), "the undone original still shows it"
  end

  test "tenancy: another household can't add, remove or open receipts" do
    entry = spend!(@household, @groceries, 500, receipt: direct.signed_id)
    other = create_household(name: "Other")
    sign_in_as owner_of(other)

    post entry_receipts_path(entry), params: { signed_ids: [ direct.signed_id ] }
    assert_response :not_found
    delete entry_receipt_path(entry, entry.receipts_attachments.first)
    assert_response :not_found
    get receipt_path(entry, file: entry.receipts_attachments.first.id)
    assert_response :not_found
    assert_equal 1, entry.reload.receipts.count
  end

  test "a receipt file of one entry can't be served through another entry" do
    a = spend!(@household, @groceries, 100, receipt: direct.signed_id)
    b = spend!(@household, @groceries, 100, receipt: direct.signed_id)
    get receipt_path(a, file: b.receipts_attachments.first.id)
    assert_response :not_found
  end

  private
    def add_partner(household)
      user = create_user("Rudo")
      household.memberships.create!(user: user, role: "member")
      user
    end
end
