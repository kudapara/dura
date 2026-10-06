# Anything not addressed to receipts@ (postmaster, typos, spam). Logged and
# left for Action Mailbox to incinerate; never bounced (no backscatter).
class BackstopMailbox < ApplicationMailbox
  def process
    Rails.logger.info({ event: "mail.unrouted", message_id: inbound_email.message_id }.to_json)
  end
end
