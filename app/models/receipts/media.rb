module Receipts
  # The one gate every receipt file passes before it is attached, whether it
  # came as a direct upload (signed blob id), a multipart file (API, coach,
  # no-JS form) or an email attachment. The browser's content type and the
  # file name are ignored: the type is read from the file's first bytes, and
  # only JPEG, PNG, WebP, HEIC/HEIF and PDF get through. The sniffed type is
  # what gets stored, so the model validations (Entry, ReceiptScan) can trust
  # blob.content_type.
  #
  # HEIC/HEIF is opened with libvips before it is accepted. A server whose
  # libvips can't decode it (libheif without the HEVC plugin) refuses it with
  # a message saying how to send it instead, rather than storing a file that
  # can be neither shown nor read.
  module Media
    MAX_BYTES = 15.megabytes
    # Pages of one receipt (a long slip in parts, front and back), and files
    # on one spend.
    MAX_PAGES = 8

    IMAGE_TYPES = %w[image/jpeg image/png image/webp image/heic image/heif].freeze
    TYPES = (IMAGE_TYPES + %w[application/pdf]).freeze
    # For <input accept>. HEIC is listed by extension too: some browsers don't
    # map image/heic to .heic files.
    ACCEPT = (TYPES + %w[.heic .heif]).join(",").freeze
    LABEL = "a photo (JPEG, PNG, WebP, HEIC) or a PDF".freeze

    HEIC_BRANDS = %w[heic heix heim heis hevc hevx].freeze
    HEIF_BRANDS = %w[mif1 msf1 heif].freeze

    class Invalid < StandardError; end

    module_function

    # The content type of a file from its first bytes, or nil if it isn't one
    # of TYPES.
    def sniff(head)
      head = head.to_s.b
      return "image/jpeg" if head.start_with?("\xFF\xD8\xFF".b)
      return "image/png" if head.start_with?("\x89PNG\r\n\x1A\n".b)
      return "image/webp" if head[0, 4] == "RIFF" && head[8, 4] == "WEBP"
      return "application/pdf" if head.start_with?("%PDF-")
      if head[4, 4] == "ftyp"
        brand = head[8, 4]
        return "image/heic" if HEIC_BRANDS.include?(brand)
        return "image/heif" if HEIF_BRANDS.include?(brand)
      end
      nil
    end

    def image?(content_type) = IMAGE_TYPES.include?(content_type.to_s)
    def pdf?(content_type) = content_type.to_s == "application/pdf"
    def heif?(content_type) = %w[image/heic image/heif].include?(content_type.to_s)

    # A file stored before this gate existed may be another image type (a GIF
    # mailed in, an odd type from an old API client). Those records must stay
    # confirmable and discardable, so the model validations let them through;
    # new files can only arrive through `attachables`, which accepts TYPES.
    LEGACY_IMAGE = %r{\Aimage/}.freeze

    def too_big_message(filename = nil)
      "#{filename.presence || "That file"} is over #{MAX_BYTES / 1.megabyte} MB. Take a photo of it instead, or shrink the PDF."
    end

    def wrong_type_message(filename = nil)
      "#{filename.presence || "That file"} isn't #{LABEL}."
    end

    def too_many_message = "A receipt can have up to #{MAX_PAGES} pages."

    # Validation shared by the models: content type, size and count of an
    # attachment list (has_many_attached).
    def validate(record, name, max: MAX_PAGES)
      attachments = record.public_send(name)
      return unless attachments.attached?
      blobs = attachments.map(&:blob)
      record.errors.add(name, "can have up to #{max} files") if blobs.size > max
      blobs.each do |blob|
        record.errors.add(name, "must be #{LABEL}") unless TYPES.include?(blob.content_type.to_s) || blob.content_type.to_s.match?(LEGACY_IMAGE)
        record.errors.add(name, "must be smaller than #{MAX_BYTES / 1.megabyte} MB") if blob.byte_size.to_i > MAX_BYTES
      end
    end

    # Checks each input and returns what to pass to `attach`: blobs for
    # direct uploads and internal blobs, { io:, filename:, content_type: }
    # hashes for files. Raises Invalid with a message for a person.
    #
    # Accepts ActiveStorage::Blob (already ours, e.g. a revised spend keeping
    # its receipts), a signed blob id String (a direct upload; refused if the
    # blob is already attached anywhere), an uploaded file (ActionDispatch /
    # Rack) or a Hash with :io, :filename.
    def attachables(inputs, max: MAX_PAGES)
      inputs = Array(inputs).compact_blank
      raise Invalid, too_many_message if inputs.size > max
      inputs.map { |input| attachable(input) }
    end

    def attachable(input)
      case input
      when ActiveStorage::Blob then input
      when String then signed_blob(input)
      when Hash then io_attachable(input[:io] || input["io"], input[:filename] || input["filename"])
      else
        raise Invalid, "Send the receipt as a file." unless input.respond_to?(:read)
        io_attachable(input, input.respond_to?(:original_filename) ? input.original_filename : nil)
      end
    end

    def signed_blob(signed_id)
      blob = ActiveStorage::Blob.find_signed!(signed_id)
      raise Invalid, "That upload was already used. Upload the file again." if blob.attachments.exists?
      raise Invalid, too_big_message(blob.filename.to_s) if blob.byte_size > MAX_BYTES
      raise Invalid, "#{blob.filename} is empty." if blob.byte_size.zero?
      type = sniff(blob.download_chunk(0...64))
      raise Invalid, wrong_type_message(blob.filename.to_s) unless type
      heif_readable!(blob.download, blob.filename.to_s) if heif?(type)
      blob.update!(content_type: type) if blob.content_type != type
      blob
    rescue ActiveSupport::MessageVerifier::InvalidSignature, ActiveRecord::RecordNotFound
      raise Invalid, "That upload expired. Upload the file again."
    end

    def io_attachable(io, filename)
      io = io.tempfile if io.respond_to?(:tempfile) && io.tempfile
      raise Invalid, "Send the receipt as a file." unless io.respond_to?(:read)
      io.rewind if io.respond_to?(:rewind)
      size = io.respond_to?(:size) ? io.size : nil
      raise Invalid, too_big_message(filename) if size && size > MAX_BYTES
      head = io.read(64)
      io.rewind
      raise Invalid, "#{filename.presence || "That file"} is empty." if head.blank?
      type = sniff(head)
      raise Invalid, wrong_type_message(filename) unless type
      if heif?(type)
        heif_readable!(io.read(MAX_BYTES + 1), filename)
        io.rewind
      end
      { io: io, filename: safe_filename(filename, type), content_type: type, identify: false }
    end

    # libvips (with libheif) must be able to open it, or it can be neither
    # shown nor read.
    def heif_readable!(data, filename)
      raise Invalid, too_big_message(filename) if data.bytesize > MAX_BYTES
      Vips::Image.new_from_buffer(data, "").avg
    rescue Vips::Error
      raise Invalid, "We can't open HEIC photos on this server yet. Send #{filename.presence || "it"} as a JPEG " \
        "(on an iPhone: Settings, Camera, Formats, Most Compatible) or as a screenshot."
    end

    def safe_filename(filename, type)
      ext = { "image/jpeg" => "jpg", "image/png" => "png", "image/webp" => "webp", "image/heic" => "heic",
              "image/heif" => "heif", "application/pdf" => "pdf" }.fetch(type)
      base = File.basename(filename.to_s, ".*").gsub(/[^\w.\- ]/, "").strip.first(60).presence || "receipt"
      "#{base}.#{ext}"
    end

    # A JPEG copy of an image file at path, for the vision model: HEIC isn't
    # accepted by every model, and EXIF (location) is dropped on the way.
    def jpeg_for_reading(path)
      ImageProcessing::Vips.source(path).resize_to_limit(2000, 2000).convert("jpg").saver(strip: true, quality: 85).call
    end
  end
end
