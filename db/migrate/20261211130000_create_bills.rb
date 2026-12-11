# Bills: what a household has committed to pay, with a due date (rent, school
# fees, DStv, a lay-by). A bill is a PLAN: nothing moves and no balance changes
# until a spend is recorded. Each due date is a bill_occurrence row, and each
# spend that pays it is a bill_payment linking the occurrence to the entry, so
# undoing the spend (which voids its entry) reopens the occurrence on its own.
class CreateBills < ActiveRecord::Migration[8.1]
  def change
    create_table :bills do |t|
      t.references :household, null: false, foreign_key: { on_delete: :cascade }
      t.references :envelope, null: false, foreign_key: { on_delete: :cascade }
      t.references :created_by, null: false, foreign_key: { to_table: :users }
      t.string :name, null: false
      t.bigint :amount_cents, null: false
      t.date :due_on, null: false
      t.string :repeat, null: false, default: "none"
      t.text :note
      t.datetime :archived_at
      t.timestamps
    end
    add_index :bills, [ :household_id, :archived_at ]
    add_check_constraint :bills, "amount_cents > 0", name: "bills_amount_positive"
    add_check_constraint :bills, "repeat IN ('none','weekly','monthly','yearly')", name: "bills_repeat"
    add_check_constraint :bills, "char_length(name) BETWEEN 1 AND 60", name: "bills_name_length"

    # One row per due date of a bill. amount_cents is the amount as it stood for
    # that occurrence: editing a bill changes future ones, "this one" changes
    # just its own row. skipped_at means "not this time", which is not a payment.
    create_table :bill_occurrences do |t|
      t.references :household, null: false, foreign_key: { on_delete: :cascade }
      t.references :bill, null: false, foreign_key: { on_delete: :cascade }
      t.date :due_on, null: false
      t.bigint :amount_cents, null: false
      t.datetime :skipped_at
      t.timestamps
    end
    add_index :bill_occurrences, [ :bill_id, :due_on ], unique: true
    add_index :bill_occurrences, [ :household_id, :due_on ]
    add_check_constraint :bill_occurrences, "amount_cents > 0", name: "bill_occurrences_amount_positive"

    # A spend paying (part of) a bill. The entry carries the money; this row
    # only says which occurrence it settled. Payments on a voided entry don't
    # count, so an undo reopens the occurrence without touching this table.
    create_table :bill_payments do |t|
      t.references :household, null: false, foreign_key: { on_delete: :cascade }
      t.references :bill_occurrence, null: false, foreign_key: { on_delete: :cascade }
      t.references :entry, null: false, foreign_key: { on_delete: :cascade }
      t.bigint :amount_cents, null: false
      t.timestamps
    end
    add_index :bill_payments, [ :bill_occurrence_id, :entry_id ], unique: true
    add_check_constraint :bill_payments, "amount_cents > 0", name: "bill_payments_amount_positive"
  end
end
