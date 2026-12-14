# Mail sent or forwarded to receipts+<token>@... becomes receipt scans for the
# member that owns the token: one scan per photo or PDF attachment, or one scan
# from the email text when there are no attachments (e-receipts, invoices).
# Unknown tokens are dropped quietly (no bounce, so no backscatter).
class ReceiptsMailbox < ApplicationMailbox
  MAX_ATTACHMENTS = 5
  ACCEPTED = %r{\A(image/(jpeg|png|webp|heic|heif)|application/pdf|application/octet-stream)\z}

  def process
    membership = Receipts::Inbox.membership_for(mail)
    return log("unknown_address") unless membership
    household, user = membership.household, membership.user
    # Nothing is stored about someone who hasn't given the core consent (Legal 5.1).
    return log("no_consent", household) unless user.core_consent? && !user.disabled?
    return log("daily_limit", household) if ReceiptScan.limit_reached?(household)

    # Each file passes Receipts::Media (type read from the bytes); one that
    # doesn't is skipped.
    scans = attachments.first(MAX_ATTACHMENTS).filter_map do |part|
      page = Receipts::Media.attachable({ io: StringIO.new(part.decoded), filename: part.filename.presence || "receipt" })
      scan = household.receipt_scans.new(user: user, source: "email")
      scan.pages.attach(page)
      scan
    rescue Receipts::Media::Invalid
      log("invalid", household)
      nil
    end
    if scans.empty? && body_text.present?
      scans << household.receipt_scans.new(user: user, source: "email", email_text: "Subject: #{mail.subject}\n\n#{body_text}")
    end
    scans.each do |scan|
      next log("invalid", household) unless scan.save
      Receipts::ReadJob.perform_later(scan.id)
    end
  end

  private
    def attachments
      mail.attachments.select { |a| a.mime_type.to_s.match?(ACCEPTED) && a.decoded.bytesize.between?(1, Receipts::Media::MAX_BYTES) }
    end

    def body_text
      @body_text ||= begin
        part = mail.multipart? ? (mail.text_part || mail.html_part) : mail
        text = part&.decoded.to_s
        text = ActionController::Base.helpers.strip_tags(text.gsub(%r{<(style|script)[^>]*>.*?</\1>}mi, " ")) if part&.mime_type == "text/html"
        CGI.unescapeHTML(text).gsub(/[ \t]+/, " ").gsub(/\n{3,}/, "\n\n").strip.first(Receipts::Reader::MAX_EMAIL_CHARS)
      end
    end

    def log(reason, household = nil)
      Rails.logger.info({ event: "receipt.mail_dropped", reason: reason, household_id: household&.id }.to_json)
    end
end
