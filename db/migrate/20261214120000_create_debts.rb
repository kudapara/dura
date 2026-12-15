# Debts the household owes OUTSIDE Dura (a credit card, a store account, a bank
# loan, money from family) and the payoff plan's remembered settings.
#
# A debt is a record of what was agreed, not a bank balance: nothing here ever
# changes an envelope or the ledger. Logging a payment can ALSO record an
# ordinary spend (Debts::Pay), and that spend's entry is linked from the event.
class CreateDebts < ActiveRecord::Migration[8.1]
  def change
    create_table :debts do |t|
      t.references :household, null: false, foreign_key: { on_delete: :cascade }
      t.references :created_by, null: false, foreign_key: { to_table: :users }
      t.string :name, null: false
      t.string :kind, null: false, default: "other"
      t.string :lender
      t.bigint :balance_cents, null: false
      t.integer :rate_bps, null: false, default: 0 # annual percentage rate, compounded monthly
      t.bigint :minimum_payment_cents, null: false, default: 0
      t.integer :due_day
      t.text :note
      t.string :status, null: false, default: "active"
      t.datetime :closed_at
      t.timestamps
    end
    add_index :debts, [ :household_id, :status ]
    add_check_constraint :debts, "balance_cents >= 0", name: "debts_balance_not_negative"
    add_check_constraint :debts, "minimum_payment_cents >= 0", name: "debts_minimum_not_negative"
    add_check_constraint :debts, "rate_bps BETWEEN 0 AND 100000", name: "debts_rate_range"
    add_check_constraint :debts, "due_day IS NULL OR due_day BETWEEN 1 AND 31", name: "debts_due_day_range"
    add_check_constraint :debts, "kind IN ('credit_card','store_account','bank_loan','family','other')", name: "debts_kind"
    add_check_constraint :debts, "status IN ('active','paid_off','archived')", name: "debts_status"
    add_check_constraint :debts, "char_length(name) BETWEEN 1 AND 60", name: "debts_name_length"

    # The debt's history: added, payments, statement corrections, paid off,
    # archived. balance_after_cents is the balance once the event applied.
    create_table :debt_events do |t|
      t.references :household, null: false, foreign_key: { on_delete: :cascade }
      t.references :debt, null: false, foreign_key: { on_delete: :cascade }
      t.references :actor, null: false, foreign_key: { to_table: :users }
      t.references :entry, foreign_key: { on_delete: :nullify }
      t.string :kind, null: false
      t.bigint :amount_cents
      t.bigint :balance_after_cents, null: false
      t.date :occurred_on, null: false
      t.text :note
      t.timestamps
    end
    add_index :debt_events, [ :debt_id, :created_at ]
    add_check_constraint :debt_events, "kind IN ('added','payment','corrected','paid_off','archived','reopened')", name: "debt_events_kind"

    # The payoff planner's choices, one row per household.
    create_table :debt_plans do |t|
      t.references :household, null: false, foreign_key: { on_delete: :cascade }, index: { unique: true }
      t.string :strategy, null: false, default: "highest_interest"
      t.bigint :extra_cents, null: false, default: 0
      t.timestamps
    end
    add_check_constraint :debt_plans, "strategy IN ('highest_interest','smallest_balance')", name: "debt_plans_strategy"
    add_check_constraint :debt_plans, "extra_cents >= 0", name: "debt_plans_extra_not_negative"
  end
end
