module Ledger
  # "Change then pay" (F1, K4): a price in one currency paid with notes of
  # another. The exchange and the spend are booked together, as two entries,
  # in one transaction; if either is refused, neither is written.
  #
  # A 10 ZiG item paid with a $1 note and 20 ZiG change: exchange $1 from the
  # USD envelope for ZiG 30 into the ZiG envelope, then spend ZiG 10 from it.
  class ExchangeThenSpend < Base
    def initialize(household:, user:, exchange:, spend:)
      super(household:, user:)
      @exchange_args, @spend_args = exchange, spend
    end

    def call
      exchange = spend = nil
      ApplicationRecord.transaction do
        exchange = Ledger::Exchange.new(household:, user:, **@exchange_args).send(:silently).call
        spend = Ledger::RecordSpend.new(household:, user:, **@spend_args).send(:silently).call
      end
      after_commit(exchange)
      after_commit(spend)
      spend
    end
  end
end
