module Catalogue
  class BackfillJob < ApplicationJob
    queue_as :default

    def perform
      lines = Backfill.call
      Rails.logger.info({ event: "catalogue.backfill", purchase_lines: lines }.to_json)
      Product.where(curated_at: nil).distinct.pluck(:household_id).each { CurateJob.perform_later(it) }
    end
  end
end
