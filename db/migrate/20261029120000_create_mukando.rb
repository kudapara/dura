# Mukando: savings groups across households (tmp/BRIEF.md M1–M12,
# tmp/BRIEF-mukando-model.md).
#
# A group has its own book and never touches the household ledger (M1): no
# entries, postings or envelopes are written here, and no household id is
# stored. Every row points at a member (mukando_members), never at a user,
# except mukando_members.user_id itself. That one column is nullable and
# SET NULL on delete: Mukando::Closure pseudonymises a closing account's
# member rows ("Former member 3") before the user row goes, so the group's
# book keeps every entry and still balances (M12, D-6).
#
# Money moves only through mukando_entries. Each entry names the location the
# money left and/or the location it landed in, so location balances always
# sum to the pool total (M3, R30). Confirmed balances count status
# 'confirmed' only (R23); a reversal marks its original 'reversed' and is
# never edited in place (R24, D-8).
class CreateMukando < ActiveRecord::Migration[8.1]
  def change
    create_table :mukando_groups do |t|
      t.string :name, null: false
      t.string :currency_code, null: false, default: "USD"
      t.string :currency_symbol, null: false, default: "$"
      t.string :time_zone, null: false, default: "Africa/Harare"
      t.integer :contribution_day, null: false
      t.bigint :keeper_member_id
      t.bigint :keeper_offer_member_id
      t.datetime :keeper_offered_at
      t.datetime :closed_circle_confirmed_at, null: false
      t.string :closed_circle_version, null: false
      t.timestamps
    end
    add_check_constraint :mukando_groups, "contribution_day BETWEEN 1 AND 28", name: "mukando_groups_contribution_day"

    create_table :mukando_members do |t|
      t.references :group, null: false, foreign_key: { to_table: :mukando_groups, on_delete: :cascade }, index: false
      t.references :user, foreign_key: { on_delete: :nullify }
      t.integer :position, null: false
      # C-5: the join consent's version, time and IP address.
      t.string :consent_version, null: false
      t.datetime :consented_at, null: false
      t.string :consent_ip
      t.datetime :joined_at, null: false
      # C-6: group consent withdrawn (or account closing). From then on only
      # entries that settle the current cycle can name her.
      t.datetime :withdrawn_at
      t.datetime :left_at
      t.string :pseudonym
      t.datetime :pseudonymised_at
      t.timestamps
    end
    add_index :mukando_members, %i[group_id position], unique: true
    add_index :mukando_members, %i[group_id user_id], unique: true, where: "user_id IS NOT NULL"
    add_check_constraint :mukando_members, "user_id IS NOT NULL OR pseudonymised_at IS NOT NULL",
      name: "mukando_members_user_or_pseudonym"

    add_foreign_key :mukando_groups, :mukando_members, column: :keeper_member_id
    add_foreign_key :mukando_groups, :mukando_members, column: :keeper_offer_member_id, on_delete: :nullify
    add_index :mukando_groups, :keeper_member_id
    add_index :mukando_groups, :keeper_offer_member_id

    # D-3: an invite holds an email and nothing else about the person, and is
    # deleted once accepted or 30 days after it was sent.
    create_table :mukando_invites do |t|
      t.references :group, null: false, foreign_key: { to_table: :mukando_groups, on_delete: :cascade }
      t.string :email, null: false
      t.string :token, null: false
      t.references :invited_by_member, null: false, foreign_key: { to_table: :mukando_members, on_delete: :cascade }
      t.datetime :expires_at, null: false
      t.timestamps
    end
    add_index :mukando_invites, :token, unique: true
    add_index :mukando_invites, %i[group_id email], unique: true
    add_index :mukando_invites, :expires_at

    # Rules are frozen at the start (R20, R44): the model marks them readonly.
    create_table :mukando_cycles do |t|
      t.references :group, null: false, foreign_key: { to_table: :mukando_groups, on_delete: :cascade }
      t.integer :number, null: false
      t.bigint :round_cents, null: false
      t.bigint :savings_cents, null: false
      t.integer :loan_charge_bps, null: false, default: 0
      t.date :starts_on, null: false
      t.integer :months, null: false
      t.string :status, null: false, default: "open"
      # C-2 / T-5: the keeper's acknowledgement of a loan charge above 0.
      t.datetime :loan_charge_acknowledged_at
      t.string :loan_charge_acknowledged_version
      t.references :started_by_member, null: false, foreign_key: { to_table: :mukando_members }
      t.datetime :closed_at
      t.references :closed_by_member, foreign_key: { to_table: :mukando_members }
      # The share-out the keeper reviewed and finalised (M8), kept as written.
      t.jsonb :share_out
      t.timestamps
    end
    add_index :mukando_cycles, %i[group_id number], unique: true
    add_index :mukando_cycles, :group_id, unique: true, where: "status = 'open'", name: "index_mukando_cycles_one_open"
    add_check_constraint :mukando_cycles, "status IN ('open', 'closed')", name: "mukando_cycles_status"
    add_check_constraint :mukando_cycles, "round_cents > 0 AND savings_cents >= 0", name: "mukando_cycles_amounts"
    add_check_constraint :mukando_cycles, "loan_charge_bps BETWEEN 0 AND 10000", name: "mukando_cycles_charge_capped"
    add_check_constraint :mukando_cycles, "months BETWEEN 2 AND 30", name: "mukando_cycles_months"
    add_check_constraint :mukando_cycles,
      "loan_charge_bps = 0 OR (loan_charge_acknowledged_at IS NOT NULL AND loan_charge_acknowledged_version IS NOT NULL)",
      name: "mukando_cycles_charge_acknowledged"

    create_table :mukando_turns do |t|
      t.references :cycle, null: false, foreign_key: { to_table: :mukando_cycles, on_delete: :cascade }, index: false
      t.references :member, null: false, foreign_key: { to_table: :mukando_members }
      t.integer :month_index, null: false
      t.timestamps
    end
    add_index :mukando_turns, %i[cycle_id member_id], unique: true
    # Deferred, so a swap can exchange two month indexes in one transaction.
    add_unique_constraint :mukando_turns, %i[cycle_id month_index], deferrable: :deferred,
      name: "mukando_turns_one_member_per_month"
    add_check_constraint :mukando_turns, "month_index >= 0", name: "mukando_turns_month_index"

    create_table :mukando_swaps do |t|
      t.references :cycle, null: false, foreign_key: { to_table: :mukando_cycles, on_delete: :cascade }
      t.references :asked_by_member, null: false, foreign_key: { to_table: :mukando_members }
      t.references :with_member, null: false, foreign_key: { to_table: :mukando_members }
      t.string :status, null: false, default: "pending"
      t.datetime :decided_at
      t.timestamps
    end
    add_check_constraint :mukando_swaps, "status IN ('pending', 'accepted', 'declined', 'cancelled')", name: "mukando_swaps_status"
    add_check_constraint :mukando_swaps, "asked_by_member_id <> with_member_id", name: "mukando_swaps_two_members"

    # K3 / R28 / D-4: a label, a holder and a kind. Never an account number.
    create_table :mukando_locations do |t|
      t.references :group, null: false, foreign_key: { to_table: :mukando_groups, on_delete: :cascade }
      t.references :holder_member, null: false, foreign_key: { to_table: :mukando_members }
      t.string :kind, null: false
      t.string :label, null: false
      t.datetime :archived_at
      t.timestamps
    end
    add_check_constraint :mukando_locations, "kind IN ('cash', 'account')", name: "mukando_locations_kind"

    # Pool loans (M7). Terms are fixed when recorded; what is repaid is
    # derived from the loan_repayment entries.
    create_table :mukando_loans do |t|
      t.references :group, null: false, foreign_key: { to_table: :mukando_groups, on_delete: :cascade }
      t.references :cycle, null: false, foreign_key: { to_table: :mukando_cycles }
      t.references :borrower_member, null: false, foreign_key: { to_table: :mukando_members }
      t.bigint :principal_cents, null: false
      t.integer :charge_bps, null: false
      t.bigint :charge_cents, null: false
      t.bigint :total_cents, null: false
      t.date :lent_on, null: false
      t.date :due_on, null: false
      # What was taken off the borrower's share-out instead of being repaid (M8).
      t.bigint :settled_from_share_cents, null: false, default: 0
      t.timestamps
    end
    add_check_constraint :mukando_loans, "principal_cents > 0", name: "mukando_loans_principal_positive"
    add_check_constraint :mukando_loans, "charge_bps BETWEEN 0 AND 10000 AND charge_cents BETWEEN 0 AND principal_cents",
      name: "mukando_loans_charge_capped"
    add_check_constraint :mukando_loans, "total_cents = principal_cents + charge_cents", name: "mukando_loans_total_fixed"
    add_check_constraint :mukando_loans, "settled_from_share_cents BETWEEN 0 AND total_cents", name: "mukando_loans_settled_range"

    create_table :mukando_entries do |t|
      t.references :group, null: false, foreign_key: { to_table: :mukando_groups, on_delete: :cascade }
      t.references :cycle, null: false, foreign_key: { to_table: :mukando_cycles }
      t.string :kind, null: false
      t.string :status, null: false, default: "pending"
      t.bigint :amount_cents, null: false
      t.bigint :round_cents, null: false, default: 0
      t.bigint :savings_cents, null: false, default: 0
      t.references :member, foreign_key: { to_table: :mukando_members }
      t.integer :month_index
      t.references :from_location, foreign_key: { to_table: :mukando_locations }
      t.references :to_location, foreign_key: { to_table: :mukando_locations }
      t.references :loan, foreign_key: { to_table: :mukando_loans }
      t.references :recorded_by_member, null: false, foreign_key: { to_table: :mukando_members }
      t.references :reverses, foreign_key: { to_table: :mukando_entries }, index: { unique: true }
      t.date :occurred_on, null: false
      t.text :note
      t.timestamps
    end
    add_index :mukando_entries, %i[cycle_id kind status]
    add_check_constraint :mukando_entries,
      "kind IN ('contribution', 'payout', 'loan_out', 'loan_repayment', 'handover', 'share_out', 'reversal')",
      name: "mukando_entries_kind"
    add_check_constraint :mukando_entries, "status IN ('pending', 'confirmed', 'disputed', 'reversed')",
      name: "mukando_entries_status"
    add_check_constraint :mukando_entries, "amount_cents > 0", name: "mukando_entries_positive"
    add_check_constraint :mukando_entries,
      "kind <> 'contribution' OR (round_cents >= 0 AND savings_cents >= 0 AND round_cents + savings_cents = amount_cents)",
      name: "mukando_entries_contribution_split"
    # M3: every money-moving kind names its locations, so balances sum to the pool.
    add_check_constraint :mukando_entries, <<~SQL.squish, name: "mukando_entries_locations"
      (kind IN ('contribution', 'loan_repayment') AND to_location_id IS NOT NULL AND from_location_id IS NULL)
      OR (kind IN ('payout', 'loan_out', 'share_out') AND from_location_id IS NOT NULL AND to_location_id IS NULL)
      OR (kind = 'handover' AND from_location_id IS NOT NULL AND to_location_id IS NOT NULL AND from_location_id <> to_location_id)
      OR (kind = 'reversal' AND from_location_id IS NULL AND to_location_id IS NULL AND reverses_id IS NOT NULL)
    SQL
    add_index :mukando_entries, :loan_id, unique: true, where: "kind = 'loan_out'", name: "index_mukando_entries_one_loan_out"

    create_table :mukando_confirmations do |t|
      t.references :entry, null: false, foreign_key: { to_table: :mukando_entries, on_delete: :cascade }, index: false
      t.references :member, null: false, foreign_key: { to_table: :mukando_members }
      t.string :state, null: false, default: "pending"
      t.text :note
      t.datetime :decided_at
      t.timestamps
    end
    add_index :mukando_confirmations, %i[entry_id member_id], unique: true
    add_check_constraint :mukando_confirmations, "state IN ('pending', 'confirmed', 'disputed')", name: "mukando_confirmations_state"
  end
end
