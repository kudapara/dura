# Household loans, Phase 1 (tmp/BRIEF.md, tmp/BRIEF-ledger.md).
#
# * loans: one row per request. The terms (principal, flat rate, interest,
#   total, months) are written once at request and never change (D3); a CHECK
#   holds total = principal + interest and interest <= principal (L-2).
# * loan_instalments: the agreed plan. Amounts always sum to the total; skip
#   and reschedule rewrite due dates/amounts of unpaid instalments only.
#   What is paid is derived from live repayments, so an undo reopens.
# * loan_events: the audit trail (D5) and the link to the ledger: a disbursed
#   or repaid event points at the household entry and, for a personal loan,
#   the pocket entry.
#
# Cash moves through entries of the new kind "loan". A personal loan crosses
# books through the new External account "loans" (neither income nor spend).
#
# User FKs don't cascade: Users::Closure re-points them to the former-member
# stand-in (REFERENCES). The pocket side is SET NULL: a closed account's pocket
# is deleted, and the household's books still balance on their own.
class CreateLoans < ActiveRecord::Migration[8.1]
  def change
    create_table :loans do |t|
      t.references :household, null: false, foreign_key: { on_delete: :cascade }
      t.string :kind, null: false
      t.string :status, null: false, default: "pending"
      t.references :requested_by, null: false, foreign_key: { to_table: :users }
      t.references :borrower, foreign_key: { to_table: :users }
      t.references :destination_envelope, foreign_key: { to_table: :envelopes }
      t.references :pocket, foreign_key: { to_table: :households, on_delete: :nullify }
      t.bigint :principal_cents, null: false
      t.integer :rate_bps, null: false, default: 0
      t.bigint :interest_cents, null: false, default: 0
      t.bigint :total_cents, null: false
      t.integer :months, null: false
      t.date :start_on, null: false
      t.text :purpose
      t.references :decided_by, foreign_key: { to_table: :users }
      t.datetime :decided_at
      t.text :decision_note
      t.datetime :disbursed_at
      t.datetime :closed_at
      t.datetime :cancelled_at
      t.timestamps
    end
    add_index :loans, %i[household_id status]
    add_check_constraint :loans, "kind IN ('personal', 'joint')", name: "loans_kind"
    add_check_constraint :loans, "status IN ('pending', 'declined', 'cancelled', 'open', 'closed')", name: "loans_status"
    add_check_constraint :loans, "principal_cents > 0", name: "loans_principal_positive"
    add_check_constraint :loans, "rate_bps BETWEEN 0 AND 10000 AND interest_cents BETWEEN 0 AND principal_cents",
      name: "loans_interest_capped"
    add_check_constraint :loans, "total_cents = principal_cents + interest_cents", name: "loans_total_fixed"
    add_check_constraint :loans, "months BETWEEN 1 AND 60", name: "loans_months_range"
    add_check_constraint :loans, "(kind = 'personal') = (borrower_id IS NOT NULL)", name: "loans_personal_has_borrower"
    add_check_constraint :loans, "kind = 'personal' OR destination_envelope_id IS NOT NULL", name: "loans_joint_has_envelope"

    create_table :loan_instalments do |t|
      t.references :loan, null: false, foreign_key: { on_delete: :cascade }, index: false
      t.references :household, null: false, foreign_key: { on_delete: :cascade }
      t.integer :position, null: false
      t.date :due_on, null: false
      t.bigint :amount_cents, null: false
      t.timestamps
    end
    add_index :loan_instalments, %i[loan_id position], unique: true
    add_check_constraint :loan_instalments, "amount_cents > 0", name: "loan_instalments_positive"

    create_table :loan_events do |t|
      t.references :loan, null: false, foreign_key: { on_delete: :cascade }
      t.references :household, null: false, foreign_key: { on_delete: :cascade }
      t.string :kind, null: false
      t.references :actor, null: false, foreign_key: { to_table: :users }
      t.bigint :amount_cents
      t.text :note
      t.references :entry, foreign_key: { on_delete: :cascade }, index: { unique: true }
      t.references :pocket_entry, foreign_key: { to_table: :entries, on_delete: :nullify }, index: { unique: true }
      t.jsonb :details, null: false, default: {}
      t.timestamps
    end
    add_check_constraint :loan_events,
      "kind IN ('requested', 'approved', 'declined', 'cancelled', 'disbursed', 'disbursement_undone', 'repaid', " \
      "'repayment_undone', 'skipped', 'rescheduled', 'forgiven', 'closed', 'reopened')", name: "loan_events_kind"

    reversible do |dir|
      dir.up do
        execute "ALTER TABLE entries DROP CONSTRAINT entries_kind"
        execute "ALTER TABLE entries ADD CONSTRAINT entries_kind CHECK (kind IN ('cash_in', 'spend', 'move', 'settle', 'adjustment', 'loan'))"
        execute "ALTER TABLE postings DROP CONSTRAINT postings_external_accounts"
        execute "ALTER TABLE postings ADD CONSTRAINT postings_external_accounts CHECK " \
          "(account_type <> 'External' OR account_id IN ('income', 'expense', 'exchange_cost', 'adjustment', 'loans'))"
      end
      dir.down do
        execute "ALTER TABLE entries DROP CONSTRAINT entries_kind"
        execute "ALTER TABLE entries ADD CONSTRAINT entries_kind CHECK (kind IN ('cash_in', 'spend', 'move', 'settle', 'adjustment'))"
        execute "ALTER TABLE postings DROP CONSTRAINT postings_external_accounts"
        execute "ALTER TABLE postings ADD CONSTRAINT postings_external_accounts CHECK " \
          "(account_type <> 'External' OR account_id IN ('income', 'expense', 'exchange_cost', 'adjustment'))"
      end
    end
  end
end
