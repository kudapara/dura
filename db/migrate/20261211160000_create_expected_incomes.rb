# Expected income: money the household knows is coming (a salary, a client
# payment) and the dates it should arrive. Like a bill, it is a PLAN: nothing
# moves and no balance changes until the cash-in is actually recorded. Each
# expected date is an expected_income_occurrence row, and a cash-in that
# arrives can be linked to it (received_entry_id), so "did it come?" is
# answered by the ledger, not by a tick box.
class CreateExpectedIncomes < ActiveRecord::Migration[8.1]
  def change
    create_table :expected_incomes do |t|
      t.references :household, null: false, foreign_key: { on_delete: :cascade }
      t.references :funding_source, null: false, foreign_key: { on_delete: :cascade }
      t.references :created_by, null: false, foreign_key: { to_table: :users }
      t.string :name, null: false
      t.bigint :amount_cents, null: false
      t.date :expected_on, null: false
      t.string :repeat, null: false, default: "none"
      t.text :note
      t.datetime :archived_at
      t.timestamps
    end
    add_index :expected_incomes, [ :household_id, :archived_at ]
    add_check_constraint :expected_incomes, "amount_cents > 0", name: "expected_incomes_amount_positive"
    add_check_constraint :expected_incomes, "repeat IN ('none','weekly','monthly','yearly')", name: "expected_incomes_repeat"
    add_check_constraint :expected_incomes, "char_length(name) BETWEEN 1 AND 60", name: "expected_incomes_name_length"

    # One row per expected date. received_entry_id is the cash-in that
    # arrived against it; a voided entry stops counting, so undoing the
    # cash-in reopens the expectation by itself.
    create_table :expected_income_occurrences do |t|
      t.references :household, null: false, foreign_key: { on_delete: :cascade }
      t.references :expected_income, null: false, foreign_key: { on_delete: :cascade }
      t.references :received_entry, null: true, foreign_key: { to_table: :entries, on_delete: :nullify }
      t.date :expected_on, null: false
      t.bigint :amount_cents, null: false
      t.timestamps
    end
    add_index :expected_income_occurrences, [ :expected_income_id, :expected_on ], unique: true,
      name: "index_expected_income_occurrences_on_income_and_date"
    add_index :expected_income_occurrences, [ :household_id, :expected_on ]
    add_check_constraint :expected_income_occurrences, "amount_cents > 0", name: "expected_income_occurrences_amount_positive"
  end
end
