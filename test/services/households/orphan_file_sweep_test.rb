require "test_helper"
require "rake"

# Terms/Privacy gate E-5 backfill: files left by households deleted before
# E-5 (only entry receipts were purged then) are found and purged.
class Households::OrphanFileSweepTest < ActiveSupport::TestCase
  setup do
    @gone = create_household(name: "Deleted before E-5")
    @kept = create_household(name: "Still here")
    @gone_scan = scan!(@gone)
    @kept_scan = scan!(@kept)
    # Pre-E-5 delete: rows cascade, the scan's attachment row and file stay.
    Household.where(id: @gone.id).delete_all
    @orphan = ActiveStorage::Blob.find(ActiveStorage::Attachment.find_by!(record_type: "ReceiptScan", record_id: @gone_scan.id).blob_id)
    @abandoned = upload!(created_at: 3.days.ago)
    @fresh_upload = upload!(created_at: 1.hour.ago)
  end

  def png
    { io: file_fixture("receipt.png").open, filename: "receipt.png", content_type: "image/png" }
  end

  def scan!(household)
    household.receipt_scans.create!(user: owner_of(household), source: "camera", status: "ready", pages: [ png ])
  end

  def upload!(created_at:)
    ActiveStorage::Blob.create_and_upload!(**png).tap { it.update_columns(created_at: created_at) }
  end

  def stored?(blob) = ActiveStorage::Blob.service.exist?(blob.key)

  test "finds the dead household's scan image and old never-attached uploads only" do
    sweep = Households::OrphanFileSweep.new

    assert_equal({ "ReceiptScan" => 1 }, sweep.dangling_counts)
    assert_equal [ @orphan.id, @abandoned.id ].sort, sweep.orphan_blobs.pluck(:id).sort
  end

  test "apply purges them and keeps live households' files and fresh uploads" do
    result = Households::OrphanFileSweep.new.apply!

    assert_equal({ attachments_deleted: 1, blobs_purged: 2, blobs_failed: 0 }, result)
    assert_equal 0, ActiveStorage::Attachment.where(record_type: "ReceiptScan", record_id: @gone_scan.id).count
    assert_not ActiveStorage::Blob.exists?(@orphan.id)
    assert_not ActiveStorage::Blob.exists?(@abandoned.id)
    assert_not stored?(@orphan)
    assert @kept_scan.reload.pages.attached?
    assert stored?(@kept_scan.pages.first.blob)
    assert ActiveStorage::Blob.exists?(@fresh_upload.id)
  end

  test "a blob still attached to a live record is never purged" do
    ActiveStorage::Attachment.insert!({ name: "image", record_type: "ReceiptScan", record_id: @gone_scan.id,
                                        blob_id: @kept_scan.pages.first.blob.id, created_at: Time.current })

    assert_not_includes Households::OrphanFileSweep.new.orphan_blobs.pluck(:id), @kept_scan.pages.first.blob.id
    Households::OrphanFileSweep.new.apply!
    assert stored?(@kept_scan.reload.pages.first.blob)
  end

  test "multi-file receipts: every page of a gone scan is swept, a live spend's shared files stay" do
    extra = create_household(name: "Also deleted")
    multi = extra.receipt_scans.create!(user: owner_of(extra), source: "camera", status: "ready", pages: [ png, png ])
    multi_blobs = multi.pages.blobs.map(&:id)
    Household.where(id: extra.id).delete_all

    groceries = env(@kept, "Groceries")
    cash_in!(@kept, { groceries => 1_000 })
    entry = spend!(@kept, groceries, 100)
    entry.receipts.attach([ png, png ])
    Ledger::ReviseSpend.call(household: @kept, user: owner_of(@kept), entry_id: entry.id, amount_cents: 200, note: nil)
    shared = entry.receipts.blobs.map(&:id)

    sweep = Households::OrphanFileSweep.new
    assert_equal({ "ReceiptScan" => 3 }, sweep.dangling_counts)
    assert_empty multi_blobs - sweep.orphan_blobs.pluck(:id)
    assert_empty shared & sweep.orphan_blobs.pluck(:id)

    sweep.apply!
    assert_equal 0, ActiveStorage::Blob.where(id: multi_blobs).count
    assert_equal 2, ActiveStorage::Blob.where(id: shared).count
  end

  test "rake storage:sweep_orphans is a dry run unless APPLY=1" do
    Rails.application.load_tasks unless Rake::Task.task_defined?("storage:sweep_orphans")
    task = Rake::Task["storage:sweep_orphans"]
    bytes = @orphan.byte_size + @abandoned.byte_size

    out, = capture_io { task.reenable; task.invoke }
    assert_match "DRY RUN: 1 dangling attachment(s) ReceiptScan=1, 2 orphan blob(s), #{bytes} byte(s)", out
    assert ActiveStorage::Blob.exists?(@orphan.id)
    assert stored?(@orphan)

    ENV["APPLY"] = "1"
    out, = capture_io { task.reenable; task.invoke }
    assert_match "deleted 1 attachment(s), purged 2 blob(s), 0 failed", out
    assert_not stored?(@orphan)

    out, = capture_io { task.reenable; task.invoke }
    assert_match "APPLYING: 0 dangling attachment(s) (none), 0 orphan blob(s), 0 byte(s)", out
  ensure
    ENV.delete("APPLY")
  end
end
