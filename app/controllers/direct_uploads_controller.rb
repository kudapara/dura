# Authenticated Active Storage direct uploads, images only (receipts).
class DirectUploadsController < ActiveStorage::DirectUploadsController
  include Authentication
  include HouseholdScoped

  MAX_BYTES = 10.megabytes

  before_action :validate_blob

  private
    def validate_blob
      args = blob_args
      unless args[:content_type].to_s.start_with?("image/") && args[:byte_size].to_i.between?(1, MAX_BYTES)
        render json: { error: "Receipts must be images under 10 MB." }, status: :unprocessable_entity
      end
    end
end
