module Households
  # Hard delete (PRD F13): purge receipt blobs, then delete the household. All
  # tenant rows go with it through ON DELETE CASCADE foreign keys.
  class DestroyJob < ApplicationJob
    queue_as :default
    discard_on ActiveRecord::RecordNotFound

    def perform(household_id)
      household = Household.find(household_id)
      attachments = ActiveStorage::Attachment.where(record_type: "Entry", record_id: household.entries.select(:id))
      blob_ids = attachments.distinct.pluck(:blob_id)
      attachments.delete_all
      ActiveStorage::Blob.where(id: blob_ids).find_each(&:purge)
      Household.where(id: household.id).delete_all
      Rails.logger.info({ event: "household.destroyed", household_id: household_id }.to_json)
    end
  end
end
