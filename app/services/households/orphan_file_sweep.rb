module Households
  # One-off backfill for Terms/Privacy gate E-5. Before E-5, deleting a
  # household purged entry receipts only: the household's rows went (ON DELETE
  # CASCADE) but receipt-scan attachment rows and their files stayed behind,
  # pointing at scans that no longer exist. This finds and purges them:
  #
  # - dangling attachments: attachment rows whose record is gone;
  # - orphan blobs: blobs left with no attachment once those rows go, plus
  #   blobs never attached (abandoned direct uploads) older than GRACE.
  #
  # Record types that no longer name a model are reported and left alone.
  # Run through `bin/rails storage:sweep_orphans` (dry run unless APPLY=1).
  class OrphanFileSweep
    GRACE = 2.days

    attr_reader :skipped_types

    def initialize(now: Time.current)
      @now = now
      @skipped_types = []
    end

    # { "ReceiptScan" => 3, ... } for attachments whose record is gone.
    def dangling_counts
      dangling_scopes.transform_values(&:count).reject { |_, n| n.zero? }
    end

    def dangling_attachments
      dangling_scopes.values.reduce { |all, scope| all.or(scope) } || ActiveStorage::Attachment.none
    end

    # Blobs that have no attachment left once the dangling rows go, plus
    # never-attached blobs older than GRACE.
    def orphan_blobs
      dangling = dangling_attachments
      live = ActiveStorage::Attachment.where.not(id: dangling.select(:id))
      from_dangling = ActiveStorage::Blob.where(id: dangling.select(:blob_id)).where.not(id: live.select(:blob_id))
      never_attached = ActiveStorage::Blob.where.not(id: ActiveStorage::Attachment.select(:blob_id)).where(created_at: ...(@now - GRACE))
      from_dangling.or(never_attached)
    end

    # Deletes the dangling rows, then purges each orphan blob (row, file and
    # variants). A blob whose file delete fails is reported and kept, so a
    # re-run picks it up.
    def apply!
      blob_ids = orphan_blobs.pluck(:id)
      deleted = dangling_attachments.delete_all
      purged = failed = 0
      ActiveStorage::Blob.where(id: blob_ids).find_each do |blob|
        blob.purge
        ActiveStorage::Blob.exists?(blob.id) ? failed += 1 : purged += 1
      rescue StandardError => e
        failed += 1
        Rails.logger.warn({ event: "storage.sweep_error", blob_id: blob.id, error: e.class.name }.to_json)
      end
      { attachments_deleted: deleted, blobs_purged: purged, blobs_failed: failed }
    end

    private
      def dangling_scopes
        @dangling_scopes ||= ActiveStorage::Attachment.distinct.pluck(:record_type).sort.each_with_object({}) do |type, scopes|
          klass = type.safe_constantize
          unless klass.is_a?(Class) && klass < ActiveRecord::Base && klass.table_exists?
            @skipped_types << type
            next
          end
          scopes[type] = ActiveStorage::Attachment.where(record_type: type)
            .where.not(record_id: klass.unscoped.select(klass.primary_key))
        end
      end
  end
end
