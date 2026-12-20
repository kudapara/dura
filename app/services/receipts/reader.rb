module Receipts
  # Reads one ReceiptScan with a vision model (RubyLLM via the coach provider,
  # OpenRouter in production) and stores suggested line items, each with the
  # envelope the model thinks it belongs to. Suggestions only: nothing here
  # moves money. A person confirms on the review screen (Receipts::Confirm).
  class Reader
    NONE = "none".freeze
    MAX_ITEMS = 60
    MAX_EMAIL_CHARS = 20_000
    MAX_KNOWN_PRODUCTS = 150

    PROMPT = <<~MD.freeze
      You read shop receipts for a household that budgets with cash envelopes
      (mostly Zimbabwe and southern Africa; prices may be in USD, ZiG or rand).

      Return every purchased line with its final price for that line (quantity
      times unit price, after any discount printed on that line). Keep item
      names short and human ("Bread", "Cooking oil 2L"), fixing obvious OCR
      noise. Add separate lines for tax, service charges, deposits or delivery
      only when they are not already inside the line prices, and add receipt-wide
      discounts or coupons as negative amounts, so the lines add up to the total
      the customer paid. Ignore cash tendered, change, loyalty points and card
      slips.

      For each line pick the envelope it should come out of, using the exact
      envelope name from the list. Use "none" only when nothing fits. The
      household's earlier choices are strong hints: follow them for the same or
      similar items.

      Also describe each line, so the household can see what it buys over time:
      - product: the plain thing bought, without brand, size or count ("Bread",
        "Cooking oil", "Washing powder"). When it is the same thing as an entry
        in the household's list of things it already buys, use that exact name.
        Leave it empty for lines that are not goods (tax, service charge,
        delivery, deposits, discounts).
      - quantity: how many units were bought (2 for two loaves). Use 1 when the
        slip does not say, and for goods sold loose by weight or volume.
      - size: the pack size or weight as printed ("2L", "700g", "1.2kg"), or
        empty when there is none.

      If the image or email is not a purchase receipt or invoice, set
      is_receipt to false and leave items empty.
    MD

    def self.call(scan) = new(scan).call

    def initialize(scan)
      @scan = scan
      @household = scan.household
    end

    def call
      return fail!("Receipt reading isn't switched on yet. Add the lines by hand.") unless Receipts.configured?
      return fail!("#{AiGate::OFF_MESSAGE} Add the lines by hand.") unless AiGate.allowed?(household: @household, user: ai_user)

      data, tokens = read
      apply(data, tokens)
    rescue RubyLLM::Error, Faraday::Error, Timeout::Error, JSON::ParserError, ActiveStorage::FileNotFoundError, Vips::Error => e
      # A JSON::ParserError message quotes the model's reply, i.e. the
      # receipt's merchant and lines, so only the class is logged for it.
      detail = e.is_a?(JSON::ParserError) ? nil : e.message.to_s.truncate(200)
      Rails.logger.warn({ event: "receipt.read_error", scan_id: @scan.id, error: e.class.name, message: detail }.compact.to_json)
      fail!("We couldn't read this one. Add the lines by hand or try a clearer photo.")
    end

    def envelopes
      @envelopes ||= @household.envelopes.spendable.ordered.to_a
    end

    def schema
      {
        name: "receipt",
        schema: {
          type: "object",
          additionalProperties: false,
          properties: {
            is_receipt: { type: "boolean" },
            merchant: { type: "string", description: "Shop or company name" },
            date: { type: "string", description: "Purchase date as YYYY-MM-DD, or empty if not printed" },
            currency: { type: "string", description: "ISO code such as USD, ZWG or ZAR, or empty if unclear" },
            total: { type: "number", description: "Total paid" },
            items: {
              type: "array",
              items: {
                type: "object",
                additionalProperties: false,
                properties: {
                  name: { type: "string" },
                  amount: { type: "number" },
                  envelope: { type: "string", enum: envelopes.map(&:name).uniq + [ NONE ] },
                  product: { type: "string", description: "The plain thing bought, or empty if the line is not goods" },
                  quantity: { type: "number", description: "Units bought; 1 if not printed" },
                  size: { type: "string", description: "Pack size or weight as printed, or empty" }
                },
                required: %w[name amount envelope product quantity size]
              }
            }
          },
          required: %w[is_receipt merchant date currency total items]
        }
      }
    end

    # The household-specific half of the prompt: envelopes and past choices.
    def context
      lines = envelopes.map do |e|
        budget = e.budget? ? " (budget #{@household.format_money(e.monthly_budget_cents)} a month)" : ""
        "- #{e.name}#{budget}"
      end
      hints = past_choices.map { |name, envelope| "- #{name} -> #{envelope}" }
      text = +"Envelopes:\n#{lines.join("\n")}\n"
      text << "\nEarlier choices in this household:\n#{hints.join("\n")}\n" if hints.any?
      text << "\nThings this household already buys:\n#{known_products.join(", ")}\n" if known_products.any?
      text << "\nHousehold currency: #{@household.currency_code} (#{@household.currency_symbol}).\n"
      text
    end

    private
      # K-5: an emailed receipt is household background work (any current
      # member's AI consent); a photo someone uploaded (camera, coach) needs
      # that person's own consent. In a pocket AiGate checks the owner either way.
      def ai_user
        @scan.source == "email" ? nil : @scan.user
      end

      # Seam for tests: returns [Hash, tokens].
      def read
        chat = AiGate.chat(household: @household, user: ai_user, model: Receipts.model, provider: Receipts.provider, assume_model_exists: true)
          .with_instructions(PROMPT)
          .with_schema(schema)
          .with_temperature(0)
        response = with_attachments do |paths|
          question = "#{context}\n#{read_request(paths.size)}"
          question += "\n\nThe receipt arrived as this email:\n\n#{email_text}" if paths.empty?
          paths.any? ? chat.ask(question, with: paths) : chat.ask(question)
        end
        tokens = Coach.tokens_used(response)
        Coach.log_usage(@household, tokens: tokens, kind: "receipt")
        content = response.content
        [ content.is_a?(Hash) ? content : JSON.parse(content.to_s), tokens ]
      end

      def read_request(pages)
        return "Read this receipt." if pages <= 1
        "Read this receipt. It comes as #{pages} files, in order: photos or PDF pages of ONE receipt (a long " \
          "slip photographed in parts, or front and back). Read them together as one receipt: list each line " \
          "once, even where the photos overlap, and take the total from the end of the receipt."
      end

      # Local paths of every page, in upload order. HEIC/HEIF pages are turned
      # into JPEG first (not every model takes HEIC), with metadata stripped.
      def with_attachments(blobs = @scan.pages_attachments.includes(:blob).order(:id).map(&:blob), paths = [], &block)
        return yield(paths) if blobs.empty?
        blob, *rest = blobs
        blob.open(tmpdir: Dir.tmpdir) do |file|
          if Receipts::Media.heif?(blob.content_type)
            jpeg = Receipts::Media.jpeg_for_reading(file.path)
            begin
              with_attachments(rest, paths + [ jpeg.path ], &block)
            ensure
              jpeg.close!
            end
          else
            with_attachments(rest, paths + [ file.path ], &block)
          end
        end
      end

      def email_text
        @scan.email_text.to_s.first(MAX_EMAIL_CHARS)
      end

      def past_choices
        ReceiptScanItem.joins(:receipt_scan, :envelope)
          .where(receipt_scans: { household_id: @household.id, status: "confirmed" }, envelopes: { archived_at: nil })
          .order(id: :desc).limit(200).pluck(:name, "envelopes.name")
          .uniq { |name, _| name.downcase }.first(40)
      end

      # The catalogue names the model should reuse, most recently bought first.
      def known_products
        @known_products ||= @household.products.order(updated_at: :desc, id: :desc).limit(MAX_KNOWN_PRODUCTS).pluck(:name)
      end

      def apply(data, tokens)
        data = data.to_h.stringify_keys
        items = Array(data["items"]).first(MAX_ITEMS).filter_map { |row| item_from(row) }
        unless data["is_receipt"] && items.any?
          return fail!("That doesn't look like a receipt. Add the lines by hand if it is one.", tokens: tokens)
        end

        ReceiptScan.transaction do
          @scan.items.delete_all
          items.each_with_index { |attrs, i| @scan.items.create!(attrs.merge(position: i)) }
          @scan.update!(status: "ready", error: nil, tokens: @scan.tokens + tokens,
            merchant: data["merchant"].to_s.squish.first(80).presence,
            purchased_on: parse_date(data["date"]),
            total_cents: cents(data["total"]),
            currency: data["currency"].to_s.strip.upcase.first(8).presence)
        end
        @scan
      end

      def item_from(row)
        row = row.to_h.stringify_keys
        name = row["name"].to_s.squish
        amount = cents(row["amount"])
        return if name.blank? || amount.nil? || amount.zero?
        { name: name, amount_cents: amount, envelope: envelopes.find { |e| e.name == row["envelope"] } }
          .merge(description_from(row, amount))
      end

      # What the line is, for the catalogue (Catalogue::RecordReceipt). A
      # quantity is always stored, so a described line with no product is
      # known to be a fee rather than a line nobody described.
      def description_from(row, amount)
        quantity = BigDecimal(row["quantity"].to_s, exception: false)
        quantity = 1 unless quantity&.between?(0.001, 9999)
        product = amount.positive? ? row["product"].to_s.squish.first(Product::NAME_LENGTH).presence : nil
        { product_name: product, quantity: quantity, size: row["size"].to_s.squish.first(20).presence }
      end

      def cents(value)
        return if value.nil? || value.to_s.strip.empty?
        (BigDecimal(value.to_s) * 100).round.to_i
      rescue ArgumentError
        nil
      end

      def parse_date(value)
        date = Date.iso8601(value.to_s)
        date if date.between?(@household.today - 400, @household.today + 1)
      rescue Date::Error
        nil
      end

      def fail!(message, tokens: 0)
        @scan.update!(status: "failed", error: message, tokens: @scan.tokens + tokens)
        @scan
      end
  end
end
