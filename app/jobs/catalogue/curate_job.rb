module Catalogue
  # Queued whenever a household gains products nobody has looked at yet. Does
  # nothing when AI is off for the household or nothing is waiting.
  class CurateJob < ApplicationJob
    queue_as :default
    discard_on ActiveRecord::RecordNotFound

    # Queuing must never stop a purchase being recorded.
    def self.later(household_id)
      perform_later(household_id)
    rescue StandardError => error
      Rails.error.report(error, handled: true, context: { household_id: household_id })
    end

    def perform(household_id)
      Curator.call(Household.find(household_id))
    end
  end
end
