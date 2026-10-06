require "net/imap"

module Receipts
  # Pulls receipt mail out of the Stalwart mailbox over IMAP and hands each
  # message to Action Mailbox (which routes it to ReceiptsMailbox). Runs every
  # minute from config/recurring.yml. A message is deleted from the mailbox
  # only after Action Mailbox has stored it.
  class FetchMailJob < ApplicationJob
    queue_as :default
    limits_concurrency to: 1, key: "receipts-fetch-mail", duration: 5.minutes

    MAX_BYTES = 25.megabytes
    BATCH = 25
    # Forwarded receipts can be scored as spam; the token or a verified sender
    # is what authorises a message, so Junk is read too.
    FOLDERS = [ "INBOX", "Junk Mail" ].freeze

    def perform
      return unless Receipts::Inbox.imap_configured?

      imap = connect
      FOLDERS.each { |folder| drain(imap, folder) }
    ensure
      begin
        imap&.logout
        imap&.disconnect
      rescue StandardError
        nil
      end
    end

    private
      def connect
        verify = ENV["RECEIPTS_IMAP_VERIFY"] == "none" ? OpenSSL::SSL::VERIFY_NONE : OpenSSL::SSL::VERIFY_PEER
        imap = Net::IMAP.new(ENV["RECEIPTS_IMAP_HOST"], port: ENV.fetch("RECEIPTS_IMAP_PORT", 993).to_i,
          ssl: { verify_mode: verify }, open_timeout: 15, idle_response_timeout: 15)
        imap.login(ENV["RECEIPTS_IMAP_USERNAME"], ENV["RECEIPTS_IMAP_PASSWORD"])
        imap
      end

      def drain(imap, folder)
        imap.select(folder)
        uids = imap.uid_search([ "UNDELETED" ]).first(BATCH)
        uids.each { |uid| ingest(imap, uid) }
        imap.expunge if uids.any?
      rescue Net::IMAP::NoResponseError
        nil # folder missing on this server
      end

      def ingest(imap, uid)
        size = imap.uid_fetch(uid, "RFC822.SIZE")&.first&.attr&.fetch("RFC822.SIZE", 0).to_i
        if size <= MAX_BYTES
          raw = imap.uid_fetch(uid, "BODY.PEEK[]")&.first&.attr&.fetch("BODY[]", nil)
          ActionMailbox::InboundEmail.create_and_extract_message_id!(raw) if raw.present?
        else
          Rails.logger.warn({ event: "receipt.mail_too_big", bytes: size }.to_json)
        end
        imap.uid_store(uid, "+FLAGS", [ :Deleted ])
      rescue ActiveRecord::RecordNotUnique
        imap.uid_store(uid, "+FLAGS", [ :Deleted ]) # already ingested
      end
  end
end
