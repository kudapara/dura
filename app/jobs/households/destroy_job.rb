module Households
  # Hard delete (PRD F13): purge every stored file of the household (entry
  # receipts, receipt-scan images, see StoredFiles), then delete the household.
  # All tenant rows go with it through ON DELETE CASCADE foreign keys.
  class DestroyJob < ApplicationJob
    queue_as :default
    discard_on ActiveRecord::RecordNotFound

    def perform(household_id)
      household = Household.find(household_id)
      attachments = StoredFiles.attachments_for(household.id)
      blob_ids = attachments.distinct.pluck(:blob_id)
      attachments.delete_all
      # Blob#purge also drops the blob's variants and their files.
      ActiveStorage::Blob.where(id: blob_ids).find_each(&:purge)
      Household.where(id: household.id).delete_all
      Rails.logger.info({ event: "household.destroyed", household_id: household_id, files: blob_ids.size }.to_json)
    end
  end
end
