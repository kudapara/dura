require "test_helper"

class ReceiptsTest < ActionDispatch::IntegrationTest
  setup do
    @household = create_household
    @user = owner_of(@household)
    @groceries = env(@household, "Groceries")
    cash_in!(@household, { @groceries => 5_000 })
    sign_in_as @user
  end

  def upload_blob(file = "receipt.png", type = "image/png")
    ActiveStorage::Blob.create_and_upload!(io: file_fixture(file).open, filename: file, content_type: type)
  end

  test "a spend with a receipt is served only via a short-lived signed redirect" do
    blob = upload_blob
    post envelope_spends_path(@groceries), params: { spend: { amount: "5", receipt_signed_id: blob.signed_id } }
    entry = @household.entries.find_by!(kind: "spend")
    assert entry.receipt.attached?

    get receipt_path(entry)
    assert_response :redirect
    assert_match %r{/rails/active_storage/disk/}, response.location
    assert_equal "private, no-store", response.headers["Cache-Control"]
  end

  test "another household cannot reach the receipt" do
    entry = spend!(@household, @groceries, 500, receipt: upload_blob.signed_id)
    other = create_household(name: "Other")
    sign_in_as owner_of(other)
    get receipt_path(entry)
    assert_response :not_found
  end

  test "non-image receipts are refused" do
    assert_raises(ActiveRecord::RecordInvalid) do
      spend!(@household, @groceries, 500, receipt: upload_blob("notes.txt", "text/plain").signed_id)
    end
    assert_equal 1, @household.entries.count
  end

  test "direct uploads are authenticated and image-only" do
    blob = { blob: { filename: "r.png", byte_size: 100, checksum: "abc", content_type: "image/png" } }
    post direct_uploads_path, params: blob, as: :json
    assert_response :success

    post direct_uploads_path, params: { blob: blob[:blob].merge(content_type: "application/pdf") }, as: :json
    assert_response :unprocessable_entity

    post direct_uploads_path, params: { blob: blob[:blob].merge(byte_size: 11.megabytes) }, as: :json
    assert_response :unprocessable_entity

    delete session_path
    post direct_uploads_path, params: blob, as: :json
    assert_response :redirect
  end

  test "there are no permanent public blob routes" do
    entry = spend!(@household, @groceries, 500, receipt: upload_blob.signed_id)
    assert_raises(NoMethodError) { Rails.application.routes.url_helpers.rails_blob_path(entry.receipt, only_path: true) }
  end
end
