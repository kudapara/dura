# Multi-currency, slice 3: the exchange entry (design D3, R6-R10). An
# exchange changes notes of one currency for another between two envelopes:
#
#   from envelope  -(from + fee)  from currency
#   external:exchange  +from      from currency
#   external:exchange_cost +fee   from currency (optional, R9)
#   external:exchange  -to        to currency
#   to envelope    +to            to currency
#
# Each currency nets to zero. The detail row keeps both amounts; the rate is
# never stored, it is to/from (exact).
#
# Production: the exchanges table is new; the two CHECK constraints are
# re-added NOT VALID and validated separately, so the validation scan takes
# only a SHARE UPDATE EXCLUSIVE lock (reads and writes carry on).
class CreateExchanges < ActiveRecord::Migration[8.1]
  OLD_KINDS = %w[cash_in spend move settle adjustment loan write_off].freeze
  OLD_EXTERNAL = %w[income expense exchange_cost adjustment loans].freeze

  def up
    execute "SET LOCAL lock_timeout = '5s'"

    create_table :exchanges do |t|
      t.references :entry, null: false, foreign_key: { on_delete: :cascade }, index: { unique: true }
      t.references :household, null: false, foreign_key: { on_delete: :cascade }
      t.references :from_envelope, null: false, foreign_key: { to_table: :envelopes }
      t.references :to_envelope, null: false, foreign_key: { to_table: :envelopes }
      t.bigint :from_cents, null: false
      t.bigint :to_cents, null: false
      t.string :from_currency_code, null: false
      t.string :to_currency_code, null: false
      t.bigint :fee_cents, null: false, default: 0
      t.timestamps
      t.check_constraint "from_cents > 0 AND to_cents > 0 AND fee_cents >= 0", name: "exchanges_amounts"
      t.check_constraint "from_envelope_id <> to_envelope_id", name: "exchanges_two_envelopes"
      t.check_constraint "from_currency_code <> to_currency_code", name: "exchanges_two_currencies"
    end
    add_index :exchanges, [ :household_id, :from_currency_code, :to_currency_code, :created_at ], name: "index_exchanges_on_pair"

    replace_check :entries, "entries_kind", "kind", OLD_KINDS + %w[exchange]
    replace_check :postings, "postings_external_accounts", nil, OLD_EXTERNAL + %w[exchange]
  end

  def down
    execute "DELETE FROM entries WHERE kind = 'exchange'"
    replace_check :postings, "postings_external_accounts", nil, OLD_EXTERNAL
    replace_check :entries, "entries_kind", "kind", OLD_KINDS
    drop_table :exchanges
  end

  private
    def replace_check(table, name, column, values)
      list = values.map { connection.quote(it) }.join(", ")
      expression = column ? "#{column} IN (#{list})" : "account_type <> 'External' OR account_id IN (#{list})"
      execute "ALTER TABLE #{table} DROP CONSTRAINT #{name}"
      execute "ALTER TABLE #{table} ADD CONSTRAINT #{name} CHECK (#{expression}) NOT VALID"
      execute "ALTER TABLE #{table} VALIDATE CONSTRAINT #{name}"
    end
end
