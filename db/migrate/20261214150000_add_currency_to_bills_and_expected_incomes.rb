# Multi-currency, slice 7: a bill is in the currency of the envelope that
# pays it, an expected income in the currency of the account it arrives in.
# Stored on the row (an envelope can be archived and a bill outlives it), so
# committed / paid / still due and the month plan can be shown per currency.
#
# Production: same pattern as AddCurrenciesToTheLedger. Constant default (no
# rewrite), backfill only where the currency isn't USD, drop the default, and
# a BEFORE INSERT trigger fills a missing currency for the previous release.
class AddCurrencyToBillsAndExpectedIncomes < ActiveRecord::Migration[8.1]
  def up
    execute "SET LOCAL lock_timeout = '5s'"
    add_column :bills, :currency_code, :string, null: false, default: "USD"
    add_column :expected_incomes, :currency_code, :string, null: false, default: "USD"

    execute <<~SQL
      UPDATE bills b SET currency_code = e.currency_code
      FROM envelopes e WHERE e.id = b.envelope_id AND e.currency_code <> 'USD';
      UPDATE expected_incomes x SET currency_code = f.currency_code
      FROM funding_sources f WHERE f.id = x.funding_source_id AND f.currency_code <> 'USD';
    SQL

    change_column_default :bills, :currency_code, from: "USD", to: nil
    change_column_default :expected_incomes, :currency_code, from: "USD", to: nil

    execute <<~SQL
      CREATE FUNCTION fill_bill_currency() RETURNS trigger LANGUAGE plpgsql AS $$
      BEGIN
        IF NEW.currency_code IS NULL THEN
          SELECT currency_code INTO NEW.currency_code FROM envelopes WHERE id = NEW.envelope_id;
        END IF;
        RETURN NEW;
      END;
      $$;

      CREATE FUNCTION fill_expected_income_currency() RETURNS trigger LANGUAGE plpgsql AS $$
      BEGIN
        IF NEW.currency_code IS NULL THEN
          SELECT currency_code INTO NEW.currency_code FROM funding_sources WHERE id = NEW.funding_source_id;
        END IF;
        RETURN NEW;
      END;
      $$;

      CREATE TRIGGER bills_fill_currency BEFORE INSERT ON bills
        FOR EACH ROW EXECUTE FUNCTION fill_bill_currency();
      CREATE TRIGGER expected_incomes_fill_currency BEFORE INSERT ON expected_incomes
        FOR EACH ROW EXECUTE FUNCTION fill_expected_income_currency();
    SQL
  end

  def down
    execute <<~SQL
      DROP TRIGGER IF EXISTS bills_fill_currency ON bills;
      DROP TRIGGER IF EXISTS expected_incomes_fill_currency ON expected_incomes;
      DROP FUNCTION IF EXISTS fill_bill_currency();
      DROP FUNCTION IF EXISTS fill_expected_income_currency();
    SQL
    remove_column :expected_incomes, :currency_code
    remove_column :bills, :currency_code
  end
end
