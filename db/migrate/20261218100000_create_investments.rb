# Investments: things a household pays into over time and keeps (a stand, a
# car, shares). Requirements: docs/brainstorms/2026-12-18-investments-requirements.md
#
# An investment is a record, not an envelope: it never holds cash. A payment
# is one ledger entry (kind "investment"):
#
#   paying envelope      -(amount + costs)
#   external:investments +amount            what went toward it
#   external:expense     +costs             bank charges, fees, taxes
#
# What has been paid is never stored: it is the sum of the payments whose
# entry has not been undone, so an undo needs no bookkeeping here.
#
# charge_types is the household's own list of extra costs. It is not tied to
# investments, so other features can use it later.
#
# Production: three new tables; the two CHECK constraints are re-added NOT
# VALID and validated separately (reads and writes carry on).
class CreateInvestments < ActiveRecord::Migration[8.1]
  OLD_KINDS = %w[cash_in spend move settle adjustment loan write_off exchange].freeze
  OLD_EXTERNAL = %w[income expense exchange_cost adjustment loans exchange].freeze

  def up
    execute "SET LOCAL lock_timeout = '5s'"

    create_table :investments do |t|
      t.references :household, null: false, foreign_key: { on_delete: :cascade }
      t.references :created_by, null: false, foreign_key: { to_table: :users }
      # The envelope payments usually come from: a default on the form only.
      t.references :envelope, foreign_key: { on_delete: :nullify }
      t.string :name, null: false
      t.string :payee
      t.string :currency_code, null: false
      t.bigint :price_cents, null: false, default: 0 # 0: open-ended (shares)
      t.bigint :monthly_payment_cents, null: false, default: 0
      t.bigint :paid_before_cents, null: false, default: 0 # paid before Dura
      t.date :target_on
      t.text :note
      t.string :status, null: false, default: "active"
      t.datetime :closed_at
      t.timestamps
      t.check_constraint "price_cents >= 0 AND monthly_payment_cents >= 0 AND paid_before_cents >= 0", name: "investments_amounts"
      t.check_constraint "status IN ('active','archived')", name: "investments_status"
      t.check_constraint "char_length(name) BETWEEN 1 AND 60", name: "investments_name_length"
    end
    add_index :investments, [ :household_id, :status ]

    create_table :charge_types do |t|
      t.references :household, null: false, foreign_key: { on_delete: :cascade }
      t.string :name, null: false
      t.string :category, null: false, default: "fee"
      t.integer :position, null: false, default: 0
      t.datetime :archived_at
      t.timestamps
      t.check_constraint "category IN ('fee','tax','interest','other')", name: "charge_types_category"
      t.check_constraint "char_length(name) BETWEEN 1 AND 40", name: "charge_types_name_length"
    end
    add_index :charge_types, "household_id, lower(name)", unique: true, name: "index_charge_types_on_household_and_name"

    create_table :investment_payments do |t|
      t.references :entry, null: false, foreign_key: { on_delete: :cascade }, index: { unique: true }
      t.references :household, null: false, foreign_key: { on_delete: :cascade }
      t.references :investment, null: false, foreign_key: { on_delete: :cascade }
      t.references :envelope, null: false, foreign_key: true
      t.bigint :principal_cents, null: false, default: 0 # toward the investment
      t.bigint :charges_cents, null: false, default: 0   # the sum of its charges
      t.string :currency_code, null: false
      t.timestamps
      t.check_constraint "principal_cents >= 0 AND charges_cents >= 0 AND principal_cents + charges_cents > 0", name: "investment_payments_amounts"
    end

    create_table :investment_charges do |t|
      t.references :investment_payment, null: false, foreign_key: { on_delete: :cascade }
      t.references :household, null: false, foreign_key: { on_delete: :cascade }
      t.references :charge_type, null: false, foreign_key: true
      t.bigint :amount_cents, null: false
      t.timestamps
      t.check_constraint "amount_cents > 0", name: "investment_charges_amount"
    end

    replace_check :entries, "entries_kind", "kind", OLD_KINDS + %w[investment]
    replace_check :postings, "postings_external_accounts", nil, OLD_EXTERNAL + %w[investments]
  end

  def down
    execute "DELETE FROM entries WHERE kind = 'investment'"
    replace_check :postings, "postings_external_accounts", nil, OLD_EXTERNAL
    replace_check :entries, "entries_kind", "kind", OLD_KINDS
    drop_table :investment_charges
    drop_table :investment_payments
    drop_table :charge_types
    drop_table :investments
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
