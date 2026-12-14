# Authenticated Active Storage direct uploads for receipts: photos (JPEG,
# PNG, WebP, HEIC/HEIF) and PDFs. The type here is only what the browser
# claims; Receipts::Media reads the file's first bytes before it is attached.
class DirectUploadsController < ActiveStorage::DirectUploadsController
  include Authentication
  include HouseholdScoped

  MAX_BYTES = Receipts::Media::MAX_BYTES

  before_action :validate_blob

  private
    def validate_blob
      args = blob_args
      unless Receipts::Media::TYPES.include?(args[:content_type].to_s)
        return render json: { error: Receipts::Media.wrong_type_message(args[:filename]) }, status: :unprocessable_entity
      end
      unless args[:byte_size].to_i.between?(1, MAX_BYTES)
        render json: { error: Receipts::Media.too_big_message(args[:filename]) }, status: :unprocessable_entity
      end
    end
end
