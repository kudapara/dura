require "test_helper"

# Terms/Privacy gate E-5: deleting a household deletes every file it stored.
class Households::DestroyJobTest < ActiveSupport::TestCase
  setup do
    @household = create_household
    @user = owner_of(@household)
    @groceries = env(@household, "Groceries")
    cash_in!(@household, { @groceries => 10_000 })
  end

  def png
    { io: file_fixture("receipt.png").open, filename: "receipt.png", content_type: "image/png" }
  end

  def scan!(household, user = owner_of(household))
    household.receipt_scans.create!(user: user, source: "camera", status: "ready", image: png)
  end

  def stored?(blob) = ActiveStorage::Blob.service.exist?(blob.key)

  test "purges receipt-scan images and entry receipts, rows and files" do
    scan = scan!(@household)
    entry = spend!(@household, @groceries, 120)
    entry.receipt.attach(png)
    blobs = [ scan.image.blob, entry.receipt.blob ]
    assert blobs.all? { stored?(it) }

    Households::DestroyJob.perform_now(@household.id)

    assert_not Household.exists?(@household.id)
    assert_equal 0, ActiveStorage::Attachment.where(record_type: "ReceiptScan", record_id: scan.id).count
    assert_equal 0, ActiveStorage::Attachment.where(record_type: "Entry", record_id: entry.id).count
    assert_equal 0, ActiveStorage::Blob.where(id: blobs.map(&:id)).count
    assert blobs.none? { stored?(it) }, "files are deleted from the bucket"
  end

  test "another household's files stay" do
    other = create_household(name: "Gogo's")
    theirs = scan!(other)
    scan!(@household)

    Households::DestroyJob.perform_now(@household.id)

    assert theirs.reload.image.attached?
    assert stored?(theirs.image.blob)
    assert_equal 1, ActiveStorage::Attachment.count
    assert_equal 1, ActiveStorage::Blob.count
  end

  test "a household with no files is deleted too" do
    Households::DestroyJob.perform_now(@household.id)
    assert_not Household.exists?(@household.id)
  end

  test "every app model with an attachment belongs to a household or is listed as not household data" do
    Rails.application.eager_load!
    attached = ApplicationRecord.descendants.select { it.attachment_reflections.any? }.map(&:name).sort
    assert_equal %w[Entry ReceiptScan], attached - Households::StoredFiles::NOT_HOUSEHOLD

    missing = attached.reject { Households::StoredFiles::NOT_HOUSEHOLD.include?(it) || it.constantize.column_names.include?("household_id") }
    assert_empty missing, "add household_id or list the model in Households::StoredFiles::NOT_HOUSEHOLD, " \
                          "so Households::DestroyJob purges its files"
  end
end
