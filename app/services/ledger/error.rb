module Ledger
  # A user-facing validation failure inside a ledger service. Controllers show
  # the message in the form; nothing is written.
  class Error < StandardError; end
end
