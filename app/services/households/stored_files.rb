module Households
  # The Active Storage files that belong to one household (Terms/Privacy gate
  # E-5): every attachment whose record is a row of that household, whatever
  # the model (Entry receipts, ReceiptScan images, and any model that gains an
  # attachment later, as long as it carries household_id).
  #
  # test/jobs/households/destroy_job_test.rb fails if a model gets an
  # attachment without a household_id column and isn't listed below.
  module StoredFiles
    # Models with attachments that are not household data, so a household
    # delete leaves them alone. Add one only with a reason.
    NOT_HOUSEHOLD = %w[].freeze

    module_function

    def attachments_for(household_id)
      scopes = household_models.map do |klass|
        ActiveStorage::Attachment.where(record_type: klass.polymorphic_name, record_id: klass.where(household_id: household_id).select(:id))
      end
      scopes.reduce { |all, scope| all.or(scope) } || ActiveStorage::Attachment.none
    end

    # App models that hold attachments and belong to a household. Built from
    # the record types actually stored, so it needs no eager loading.
    def household_models
      ActiveStorage::Attachment.distinct.pluck(:record_type).filter_map do |type|
        klass = type.safe_constantize
        klass if household_model?(klass)
      end
    end

    def household_model?(klass)
      klass.is_a?(Class) && klass < ApplicationRecord && !NOT_HOUSEHOLD.include?(klass.name) &&
        klass.column_names.include?("household_id")
    end
  end
end
