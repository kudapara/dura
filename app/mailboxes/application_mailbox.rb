class ApplicationMailbox < ActionMailbox::Base
  routing ->(inbound_email) { Receipts::Inbox.ours?(inbound_email.mail) } => :receipts
  routing all: :backstop
end
