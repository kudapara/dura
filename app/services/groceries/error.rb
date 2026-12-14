module Groceries
  # A list action that can't be done ("Rudo is already getting this"). A
  # Ledger::Error, so the API answers 422 like every other refused write.
  class Error < Ledger::Error; end
end
