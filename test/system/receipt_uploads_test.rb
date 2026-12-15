require "application_system_test_case"

# Receipts from files, in the browser: direct uploads with progress, then the
# choice between pages of one receipt and separate receipts.
class ReceiptUploadsTest < ApplicationSystemTestCase
  setup do
    @household = create_household
    @user = owner_of(@household)
    cash_in!(@household, { env(@household, "Groceries") => 5_000 })
    # The file inputs are hidden behind "Take a photo" / "Upload" buttons and
    # named by aria-label.
    @aria = Capybara.enable_aria_label
    Capybara.enable_aria_label = true
  end

  teardown { Capybara.enable_aria_label = @aria }

  test "two files uploaded on the scan page become one receipt with two pages" do
    sign_in_through_ui(@user)
    visit new_receipt_scan_path
    assert_button "Take a photo"

    attach_file "Upload receipt photos or PDFs", [ file_fixture("receipt.jpg").to_s, file_fixture("receipt.png").to_s ], make_visible: true

    assert_selector ".rq-item[data-state=done]", count: 2
    assert_text "Are these pages of one receipt"
    click_on "One receipt, 2 pages"

    assert_text "2 pages, read together as one receipt."
    scan = @household.receipt_scans.sole
    assert_equal 2, scan.page_count
    # In upload order, with the type read from the bytes. (A photo is only
    # re-encoded in the browser when that makes it smaller; these are tiny.)
    assert_equal %w[image/jpeg image/png], scan.pages_attachments.order(:id).map { it.blob.content_type }
  end

  test "a file that isn't a receipt type is refused before upload, with a message" do
    sign_in_through_ui(@user)
    visit new_receipt_scan_path
    attach_file "Upload receipt photos or PDFs", file_fixture("notes.txt").to_s, make_visible: true
    assert_selector ".rq-item[data-state=failed]", text: "isn't a photo (JPEG, PNG, WebP, HEIC) or a PDF"
    assert_no_selector "button", text: "Read it", visible: true
    assert_equal 0, ActiveStorage::Blob.count
  end

  test "a spend carries two receipt files from the upload button" do
    sign_in_through_ui(@user)
    open_envelope("Groceries")
    within("#sheet") { click_on "Spend" }
    within "#sheet" do
      fill_in "Amount", with: "4.50"
      find("summary", text: "More").click
      assert_button "Take a photo"
      attach_file "Upload receipt photos or PDFs", [ file_fixture("receipt.png").to_s, file_fixture("receipt.pdf").to_s ], make_visible: true
      assert_selector ".rq-item[data-state=done]", count: 2
      click_on "Record $4.50"
    end
    assert_no_selector "#sheet .rq-item"
    entry = @household.entries.where(kind: "spend").sole
    assert_equal 2, entry.receipts.count
  end
end
