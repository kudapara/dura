class CreateLedger < ActiveRecord::Migration[8.1]
  def change
    create_table :envelopes do |t|
      t.references :household, null: false, foreign_key: { on_delete: :cascade }
      t.string :name, null: false
      t.string :emoji, null: false, default: ""
      t.string :color, null: false, default: "#CDA772"
      t.string :kind, null: false, default: "envelope"
      t.bigint :monthly_budget_cents, null: false, default: 0
      t.bigint :goal_cents, null: false, default: 0
      t.string :goal_name
      t.integer :position, null: false, default: 0
      t.datetime :archived_at
      t.bigint :balance_cents, null: false, default: 0
      t.timestamps
    end
    add_index :envelopes, :household_id, unique: true, where: "kind = 'piggy'", name: "index_envelopes_one_piggy_per_household"
    add_index :envelopes, [ :household_id, :position ]
    add_check_constraint :envelopes, "kind IN ('envelope','piggy')", name: "envelopes_kind"
    add_check_constraint :envelopes, "monthly_budget_cents >= 0 AND goal_cents >= 0", name: "envelopes_non_negative_targets"

    create_table :funding_sources do |t|
      t.references :household, null: false, foreign_key: { on_delete: :cascade }
      t.string :name, null: false
      t.datetime :archived_at
      t.timestamps
    end

    create_table :entries do |t|
      t.references :household, null: false, foreign_key: { on_delete: :cascade }
      t.string :kind, null: false
      t.datetime :occurred_at, null: false
      t.references :created_by, null: false, foreign_key: { to_table: :users }
      t.text :note
      t.references :reversed_entry, foreign_key: { to_table: :entries, on_delete: :cascade }
      t.datetime :voided_at
      t.jsonb :receipt_extraction
      t.timestamps
    end
    add_index :entries, [ :household_id, :occurred_at ]
    add_index :entries, [ :id, :household_id ], unique: true
    add_check_constraint :entries, "kind IN ('cash_in','spend','move','settle','adjustment')", name: "entries_kind"

    create_table :postings do |t|
      t.references :entry, null: false, foreign_key: { on_delete: :cascade }
      t.references :household, null: false, foreign_key: { on_delete: :cascade }
      t.string :account_type, null: false
      t.string :account_id, null: false
      t.bigint :amount_cents, null: false
      t.timestamps
    end
    add_index :postings, [ :household_id, :account_type, :account_id ]
    add_check_constraint :postings, "account_type IN ('Envelope','External')", name: "postings_account_type"
    add_check_constraint :postings,
      "account_type <> 'External' OR account_id IN ('income','expense','exchange_cost','adjustment')",
      name: "postings_external_accounts"
    # A posting can never belong to a different household than its entry.
    add_foreign_key :postings, :entries, column: [ :entry_id, :household_id ], primary_key: [ :id, :household_id ],
      on_delete: :cascade, name: "postings_entry_household_fk"

    create_table :cash_ins do |t|
      t.references :entry, null: false, foreign_key: { on_delete: :cascade }, index: { unique: true }
      t.references :household, null: false, foreign_key: { on_delete: :cascade }
      t.references :funding_source, null: false, foreign_key: true
      t.bigint :electronic_cents, null: false
      t.bigint :cash_cents, null: false
      t.timestamps
    end

    create_table :spends do |t|
      t.references :entry, null: false, foreign_key: { on_delete: :cascade }, index: { unique: true }
      t.references :household, null: false, foreign_key: { on_delete: :cascade }
      t.references :budget_envelope, null: false, foreign_key: { to_table: :envelopes }
      t.references :cash_envelope, null: false, foreign_key: { to_table: :envelopes }
      t.bigint :amount_cents, null: false
      t.string :category
      t.timestamps
    end
    add_check_constraint :spends, "amount_cents > 0", name: "spends_positive"

    create_table :cash_counts do |t|
      t.references :household, null: false, foreign_key: { on_delete: :cascade }
      t.references :envelope, null: false, foreign_key: { on_delete: :cascade }
      t.bigint :counted_cents, null: false
      t.bigint :expected_cents, null: false
      t.references :entry, foreign_key: { on_delete: :nullify }
      t.references :counted_by, null: false, foreign_key: { to_table: :users }
      t.string :reason
      t.timestamps
    end

    create_table :stamps do |t|
      t.references :household, null: false, foreign_key: { on_delete: :cascade }, index: false
      t.string :key, null: false
      t.datetime :awarded_at, null: false
      t.timestamps
    end
    add_index :stamps, [ :household_id, :key ], unique: true

    create_table :piggy_milestones do |t|
      t.references :household, null: false, foreign_key: { on_delete: :cascade }
      t.references :envelope, null: false, foreign_key: { on_delete: :cascade }
      t.bigint :goal_cents, null: false
      t.integer :threshold, null: false
      t.datetime :reached_at, null: false
      t.timestamps
    end
    add_index :piggy_milestones, [ :envelope_id, :goal_cents, :threshold ], unique: true, name: "index_piggy_milestones_unique"

    reversible do |dir|
      dir.up do
        execute <<~SQL
          CREATE FUNCTION check_entry_balanced() RETURNS trigger LANGUAGE plpgsql AS $$
          DECLARE
            eid bigint;
            total numeric;
          BEGIN
            IF TG_OP = 'DELETE' THEN eid := OLD.entry_id; ELSE eid := NEW.entry_id; END IF;
            SELECT COALESCE(SUM(amount_cents), 0) INTO total FROM postings WHERE entry_id = eid;
            IF total <> 0 THEN
              RAISE EXCEPTION 'ledger imbalance: postings for entry % sum to %', eid, total
                USING ERRCODE = 'check_violation';
            END IF;
            RETURN NULL;
          END;
          $$;

          CREATE CONSTRAINT TRIGGER postings_balanced
            AFTER INSERT OR UPDATE OR DELETE ON postings
            DEFERRABLE INITIALLY DEFERRED
            FOR EACH ROW EXECUTE FUNCTION check_entry_balanced();
        SQL
      end
      dir.down do
        execute "DROP TRIGGER IF EXISTS postings_balanced ON postings; DROP FUNCTION IF EXISTS check_entry_balanced();"
      end
    end
  end
end
