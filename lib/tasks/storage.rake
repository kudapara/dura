# One-off backfill for Terms/Privacy gate E-5: purge the stored files left by
# households deleted before E-5 (receipt-scan images whose scan is gone) and
# never-attached uploads. Dry run by default: it only counts.
#
#   bin/rails storage:sweep_orphans            # dry run: counts only
#   bin/rails storage:sweep_orphans APPLY=1    # delete rows + purge files
#
# Safe to re-run: a second APPLY run finds nothing to do. Production runs need
# Kuda's go.
namespace :storage do
  desc "Purge attachments whose record is gone and their orphaned blobs (dry run unless APPLY=1)"
  task sweep_orphans: :environment do
    apply = ENV["APPLY"] == "1"
    sweep = Households::OrphanFileSweep.new
    counts = sweep.dangling_counts
    blobs = sweep.orphan_blobs

    puts "#{apply ? "APPLYING" : "DRY RUN"}: #{counts.values.sum} dangling attachment(s) " \
         "#{counts.map { |type, n| "#{type}=#{n}" }.join(" ").presence || "(none)"}, " \
         "#{blobs.count} orphan blob(s), #{blobs.sum(:byte_size)} byte(s)"
    puts "skipped record types with no model: #{sweep.skipped_types.join(", ")}" if sweep.skipped_types.any?
    next unless apply

    result = sweep.apply!
    puts "deleted #{result[:attachments_deleted]} attachment(s), purged #{result[:blobs_purged]} blob(s), " \
         "#{result[:blobs_failed]} failed"
  end
end
