module Catalogue
  class BackfillJob < ApplicationJob
    queue_as :default

    def perform
      lines = Backfill.call
      Rails.logger.info({ event: "catalogue.backfill", purchase_lines: lines }.to_json)
    end
  end
end
