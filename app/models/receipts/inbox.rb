module Receipts
  # Inbound receipt email. Each member has a private address
  # receipts+<token>@<RECEIPTS_DOMAIN>. Mail for it lands in one Stalwart
  # mailbox, Receipts::FetchMailJob pulls it over IMAP into Action Mailbox and
  # ReceiptsMailbox turns it into receipt scans.
  #
  # Stalwart files plus-addressed mail under the base address and writes
  # Delivered-To without the +token, so the token is read from the visible
  # recipient headers (what a person types when forwarding). Mail that arrives
  # without a token (Bcc, auto-forward rules) is matched to a member by sender
  # address, but only when our own server recorded a DKIM or DMARC pass.
  #
  #   RECEIPTS_EMAIL=1                 show addresses in Settings
  #   RECEIPTS_DOMAIN=dura.muchiround.com
  #   RECEIPTS_IMAP_HOST / _PORT / _USERNAME / _PASSWORD / _VERIFY (peer|none)
  #   RECEIPTS_MAIL_HOST               our MTA name in Authentication-Results
  module Inbox
    TOKEN = /\A[a-z0-9]{12,40}\z/
    RECIPIENT_HEADERS = %w[To Cc Delivered-To X-Original-To X-Forwarded-To Envelope-To].freeze

    def self.enabled? = ENV["RECEIPTS_EMAIL"] == "1"
    def self.local_part = ENV["RECEIPTS_LOCAL_PART"].presence || "receipts"
    def self.domain = ENV["RECEIPTS_DOMAIN"].presence || ENV["APP_HOST"].presence || "dura.muchiround.com"
    def self.mail_host = ENV["RECEIPTS_MAIL_HOST"].presence || "mail.#{domain}"

    def self.imap_configured?
      %w[RECEIPTS_IMAP_HOST RECEIPTS_IMAP_USERNAME RECEIPTS_IMAP_PASSWORD].all? { |k| ENV[k].present? }
    end

    def self.addresses(mail)
      values = RECIPIENT_HEADERS.flat_map { |h| Array(mail.header[h]).map(&:to_s) }
      (Array(mail.recipients) + values).flat_map { |a| a.to_s.scan(/[^\s<>,;"']+@[^\s<>,;"']+/) }.map(&:downcase).uniq
    end

    # receipts+TOKEN@domain -> TOKEN (only for our local part and domain).
    def self.token_from(address)
      local, host = address.to_s.downcase.split("@", 2)
      return unless host == domain.downcase
      base, tag = local.to_s.split("+", 2)
      tag if base == local_part && tag&.match?(TOKEN)
    end

    def self.addressed_to_us?(address)
      local, host = address.to_s.downcase.split("@", 2)
      host == domain.downcase && local.to_s.split("+", 2).first == local_part
    end

    def self.membership_for(mail)
      tokens = addresses(mail).filter_map { |a| token_from(a) }
      if tokens.any?
        Membership.includes(:user, :household).find_by(receipt_email_token: tokens)
      else
        membership_by_sender(mail)
      end
    end

    # Fallback for mail with no token: an authenticated sender who belongs to
    # exactly one real (non-sample) shared household. Private pockets never
    # take untokened mail; their own address (token) still routes to them.
    def self.membership_by_sender(mail)
      from = Array(mail.from).first.to_s.downcase
      return if from.blank? || !sender_authenticated?(mail, from)
      user = User.find_by(email_address: from)
      memberships = user&.memberships&.includes(:household)&.reject { |m| m.household.demo? || m.household.pocket? }
      memberships.first if memberships&.size == 1
    end

    # Trust only the Authentication-Results our own MTA added (the first one),
    # never one a sender could have written further down.
    def self.sender_authenticated?(mail, from)
      header = Array(mail.header["Authentication-Results"]).first.to_s
      return false unless header.downcase.start_with?(mail_host.downcase)
      sender_domain = from.split("@", 2).last
      header.match?(/\bdmarc=pass\b/i) ||
        header.scan(/\bdkim=pass\b[^;]*?header\.d=([^\s;]+)/i).flatten.any? { |d| d.downcase == sender_domain }
    end

    def self.ours?(mail)
      addresses(mail).any? { |a| addressed_to_us?(a) }
    end
  end
end
