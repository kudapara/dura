# Multi-currency, slice 2 (docs/brainstorms/2026-12-11-multi-currency-requirements.md):
# every envelope, posting, funding source and cash-in carries a currency, and
# the zero-sum invariant becomes per currency.
#
# Production safety:
#   * Each new column is added NOT NULL with a constant default, which is a
#     catalogue change in Postgres 11+ (no table rewrite). The backfill then
#     touches only rows of households whose currency isn't USD (few).
#   * The defaults are then dropped and a BEFORE INSERT trigger fills a
#     missing currency from the envelope or the household, so app code that
#     doesn't know about currencies yet (the old release, during the deploy
#     switch-over) still writes rows in the household's currency.
#   * lock_timeout keeps the brief ACCESS EXCLUSIVE locks from queueing behind
#     a long query: the migration fails fast and can simply be re-run.
#   * Every existing entry has one currency, so every one still balances under
#     the per-currency check.
#
# Reversible: down restores the single-sum trigger and drops the columns. The
# one-time code alignment (K7) is not undone: it only made the code agree with
# the symbol each household already shows.
class AddCurrenciesToTheLedger < ActiveRecord::Migration[8.1]
  # The symbols a household could pick, and the currency each one means
  # (Money::Currency, copied here so the migration never changes with it).
  SYMBOL_CODES = { "$" => "USD", "ZiG" => "ZWG", "R" => "ZAR", "P" => "BWP", "£" => "GBP", "€" => "EUR" }.freeze

  def up
    execute "SET LOCAL lock_timeout = '5s'"

    # K7: the symbol is what people see; make the code agree with it, so the
    # code can become authoritative with no visible change.
    cases = SYMBOL_CODES.map { |sym, code| "WHEN #{quote(sym)} THEN #{quote(code)}" }.join(" ")
    symbols = SYMBOL_CODES.keys.map { quote(it) }.join(", ")
    execute <<~SQL
      UPDATE households SET currency_code = CASE currency_symbol #{cases} END
      WHERE currency_symbol IN (#{symbols}) AND currency_code <> CASE currency_symbol #{cases} END
    SQL

    add_column :envelopes, :currency_code, :string, null: false, default: "USD"
    add_column :postings, :currency_code, :string, null: false, default: "USD"
    add_column :funding_sources, :currency_code, :string, null: false, default: "USD"
    add_column :cash_ins, :currency_code, :string, null: false, default: "USD"
    add_column :cash_ins, :electronic_currency_code, :string, null: false, default: "USD"

    %w[envelopes postings funding_sources].each do |table|
      execute <<~SQL
        UPDATE #{table} t SET currency_code = h.currency_code
        FROM households h WHERE h.id = t.household_id AND h.currency_code <> 'USD'
      SQL
    end
    execute <<~SQL
      UPDATE cash_ins t SET currency_code = h.currency_code, electronic_currency_code = h.currency_code
      FROM households h WHERE h.id = t.household_id AND h.currency_code <> 'USD'
    SQL

    change_column_default :envelopes, :currency_code, from: "USD", to: nil
    change_column_default :postings, :currency_code, from: "USD", to: nil
    change_column_default :funding_sources, :currency_code, from: "USD", to: nil
    change_column_default :cash_ins, :currency_code, from: "USD", to: nil
    change_column_default :cash_ins, :electronic_currency_code, from: "USD", to: nil

    execute <<~SQL
      -- A row written without a currency takes its household's.
      CREATE FUNCTION fill_currency_from_household() RETURNS trigger LANGUAGE plpgsql AS $$
      BEGIN
        IF NEW.currency_code IS NULL THEN
          SELECT currency_code INTO NEW.currency_code FROM households WHERE id = NEW.household_id;
        END IF;
        RETURN NEW;
      END;
      $$;

      -- A posting written without a currency takes its envelope's (or, for an
      -- external account, its household's).
      CREATE FUNCTION fill_posting_currency() RETURNS trigger LANGUAGE plpgsql AS $$
      BEGIN
        IF NEW.currency_code IS NULL AND NEW.account_type = 'Envelope' THEN
          SELECT currency_code INTO NEW.currency_code FROM envelopes WHERE id = NEW.account_id::bigint;
        END IF;
        IF NEW.currency_code IS NULL THEN
          SELECT currency_code INTO NEW.currency_code FROM households WHERE id = NEW.household_id;
        END IF;
        RETURN NEW;
      END;
      $$;

      CREATE FUNCTION fill_cash_in_currency() RETURNS trigger LANGUAGE plpgsql AS $$
      BEGIN
        IF NEW.currency_code IS NULL THEN
          SELECT currency_code INTO NEW.currency_code FROM households WHERE id = NEW.household_id;
        END IF;
        IF NEW.electronic_currency_code IS NULL THEN NEW.electronic_currency_code := NEW.currency_code; END IF;
        RETURN NEW;
      END;
      $$;

      CREATE TRIGGER envelopes_fill_currency BEFORE INSERT ON envelopes
        FOR EACH ROW EXECUTE FUNCTION fill_currency_from_household();
      CREATE TRIGGER funding_sources_fill_currency BEFORE INSERT ON funding_sources
        FOR EACH ROW EXECUTE FUNCTION fill_currency_from_household();
      CREATE TRIGGER postings_fill_currency BEFORE INSERT ON postings
        FOR EACH ROW EXECUTE FUNCTION fill_posting_currency();
      CREATE TRIGGER cash_ins_fill_currency BEFORE INSERT ON cash_ins
        FOR EACH ROW EXECUTE FUNCTION fill_cash_in_currency();

      -- D5 / R3: for every entry and every currency in it, the postings sum
      -- to zero. Replaces the single-sum check; a one-currency entry is
      -- checked exactly as before.
      CREATE OR REPLACE FUNCTION check_entry_balanced() RETURNS trigger LANGUAGE plpgsql AS $$
      DECLARE
        eid bigint;
        bad record;
      BEGIN
        IF TG_OP = 'DELETE' THEN eid := OLD.entry_id; ELSE eid := NEW.entry_id; END IF;
        SELECT currency_code, SUM(amount_cents) AS total INTO bad FROM postings
          WHERE entry_id = eid GROUP BY currency_code HAVING SUM(amount_cents) <> 0 LIMIT 1;
        IF FOUND THEN
          RAISE EXCEPTION 'ledger imbalance: % postings for entry % sum to %', bad.currency_code, eid, bad.total
            USING ERRCODE = 'check_violation';
        END IF;
        RETURN NULL;
      END;
      $$;

      -- R2: a posting to an envelope carries that envelope's currency.
      -- Deferred, like the balance check, so a whole household can be
      -- relabelled (home currency change) inside one transaction.
      CREATE FUNCTION check_posting_envelope_currency() RETURNS trigger LANGUAGE plpgsql AS $$
      DECLARE
        envelope_currency varchar;
      BEGIN
        IF NEW.account_type <> 'Envelope' THEN RETURN NULL; END IF;
        SELECT currency_code INTO envelope_currency FROM envelopes WHERE id = NEW.account_id::bigint;
        IF envelope_currency IS DISTINCT FROM NEW.currency_code THEN
          RAISE EXCEPTION 'currency mismatch: posting % is in % but envelope % holds %',
            NEW.id, NEW.currency_code, NEW.account_id, envelope_currency USING ERRCODE = 'check_violation';
        END IF;
        RETURN NULL;
      END;
      $$;

      CREATE CONSTRAINT TRIGGER postings_envelope_currency
        AFTER INSERT OR UPDATE ON postings
        DEFERRABLE INITIALLY DEFERRED
        FOR EACH ROW EXECUTE FUNCTION check_posting_envelope_currency();

      -- ...and an envelope with history can't silently change currency.
      CREATE FUNCTION check_envelope_currency_change() RETURNS trigger LANGUAGE plpgsql AS $$
      BEGIN
        IF EXISTS (SELECT 1 FROM postings WHERE household_id = NEW.household_id AND account_type = 'Envelope'
                   AND account_id = NEW.id::text AND currency_code <> NEW.currency_code) THEN
          RAISE EXCEPTION 'currency mismatch: envelope % holds postings in another currency than %',
            NEW.id, NEW.currency_code USING ERRCODE = 'check_violation';
        END IF;
        RETURN NULL;
      END;
      $$;

      CREATE CONSTRAINT TRIGGER envelopes_currency_change
        AFTER UPDATE OF currency_code ON envelopes
        DEFERRABLE INITIALLY DEFERRED
        FOR EACH ROW EXECUTE FUNCTION check_envelope_currency_change();
    SQL
  end

  def down
    execute <<~SQL
      DROP TRIGGER IF EXISTS envelopes_currency_change ON envelopes;
      DROP FUNCTION IF EXISTS check_envelope_currency_change();
      DROP TRIGGER IF EXISTS postings_envelope_currency ON postings;
      DROP FUNCTION IF EXISTS check_posting_envelope_currency();
      DROP TRIGGER IF EXISTS envelopes_fill_currency ON envelopes;
      DROP TRIGGER IF EXISTS funding_sources_fill_currency ON funding_sources;
      DROP TRIGGER IF EXISTS postings_fill_currency ON postings;
      DROP TRIGGER IF EXISTS cash_ins_fill_currency ON cash_ins;
      DROP FUNCTION IF EXISTS fill_currency_from_household();
      DROP FUNCTION IF EXISTS fill_posting_currency();
      DROP FUNCTION IF EXISTS fill_cash_in_currency();

      CREATE OR REPLACE FUNCTION check_entry_balanced() RETURNS trigger LANGUAGE plpgsql AS $$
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
    SQL
    remove_column :cash_ins, :electronic_currency_code
    remove_column :cash_ins, :currency_code
    remove_column :funding_sources, :currency_code
    remove_column :postings, :currency_code
    remove_column :envelopes, :currency_code
  end

  private
    def quote(value) = connection.quote(value)
end
