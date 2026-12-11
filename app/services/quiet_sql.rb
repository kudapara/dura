# Runs a block with SQL logging silenced.
#
# insert_all writes its values as SQL literals, so the debug log would print
# the money inside them (bill and expected-income occurrences carry an
# amount_cents snapshot). E-1 says amounts never reach the log, at any level,
# and these rows are derived data worth nothing in a log line.
module QuietSql
  def self.call
    logger = ActiveRecord::Base.logger
    return yield unless logger

    logger.silence { yield }
  end
end
