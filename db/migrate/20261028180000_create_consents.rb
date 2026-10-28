# Legal D-1 / E-2 (Terms, Privacy and consent v1, approved 2026-10-28): the
# written consent Dura needs for household money records (CDPA s11), and the
# separate, optional AI consent (K-5).
#
# consents is an audit trail: one row per change, never updated. A grant row
# has granted_at; a withdrawal row has withdrawn_at; exactly one is set. The
# latest row per (user, kind) is the person's current answer. A trigger refuses
# UPDATE so nothing can rewrite the history; deleting rows is left to the
# account-closure flow (E-6), which decides retention.
#
# users.terms_version / terms_accepted_at record the Terms accepted with the
# same "Agree and continue" press. users.closure_requested_at marks an account
# whose owner withdrew the core consent (5.4): the E-6 closure flow acts on it.
class CreateConsents < ActiveRecord::Migration[8.1]
  def up
    create_table :consents do |t|
      t.references :user, null: false, foreign_key: { on_delete: :cascade }, index: false
      t.string :kind, null: false
      t.string :version, null: false
      t.datetime :granted_at
      t.datetime :withdrawn_at
      t.string :ip_address
      t.string :user_agent
      # How the person got their copy of the text: "email" or, for Visa users
      # with no real address, "screen" (shown with a download link). Grants only.
      t.string :copy_via
      t.datetime :created_at, null: false
    end
    add_index :consents, %i[user_id kind id]
    add_check_constraint :consents, "kind IN ('core', 'ai')", name: "consents_kind"
    add_check_constraint :consents, "(granted_at IS NULL) <> (withdrawn_at IS NULL)", name: "consents_one_event"
    add_check_constraint :consents, "copy_via IS NULL OR (copy_via IN ('email', 'screen') AND granted_at IS NOT NULL)",
      name: "consents_copy_via"

    execute <<~SQL
      CREATE FUNCTION consents_append_only() RETURNS trigger LANGUAGE plpgsql AS $$
      BEGIN
        RAISE EXCEPTION 'consents is append-only: add a new row instead of updating %', OLD.id;
      END;
      $$;
      CREATE TRIGGER consents_no_update BEFORE UPDATE ON consents
        FOR EACH ROW EXECUTE FUNCTION consents_append_only();
    SQL

    add_column :users, :terms_version, :string
    add_column :users, :terms_accepted_at, :datetime
    add_column :users, :closure_requested_at, :datetime
  end

  def down
    remove_column :users, :closure_requested_at
    remove_column :users, :terms_accepted_at
    remove_column :users, :terms_version
    drop_table :consents
    execute "DROP FUNCTION IF EXISTS consents_append_only()"
  end
end
