# Builds the catalogue from the receipts households confirmed before it
# existed. Queued as a job because nobody has a console; the job is safe to
# run again (a scan that already has purchase lines is left alone).
class BackfillItemCatalogue < ActiveRecord::Migration[8.1]
  def up
    return unless Rails.env.production?

    Catalogue::BackfillJob.set(wait: 20.minutes).perform_later
  end

  def down
  end
end
