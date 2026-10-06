class CreateReceiptScans < ActiveRecord::Migration[8.1]
  def change
    # A photographed, forwarded or coach-attached receipt waiting for a person
    # to confirm which envelopes pay for it. Nothing here touches the ledger:
    # money moves only when the scan is confirmed (Receipts::Confirm).
    create_table :receipt_scans do |t|
      t.references :household, null: false, foreign_key: { on_delete: :cascade }
      t.references :user, null: false, foreign_key: true
      t.string :source, null: false, default: "camera"
      t.string :status, null: false, default: "reading"
      t.string :merchant
      t.date :purchased_on
      t.integer :total_cents
      t.string :currency
      t.text :email_text
      t.string :error
      t.integer :tokens, null: false, default: 0
      t.datetime :confirmed_at
      t.timestamps
    end
    add_index :receipt_scans, [ :household_id, :created_at ]
    add_check_constraint :receipt_scans, "source IN ('camera','coach','email')", name: "receipt_scans_source"
    add_check_constraint :receipt_scans, "status IN ('reading','ready','failed','confirmed','discarded')", name: "receipt_scans_status"

    create_table :receipt_scan_items do |t|
      t.references :receipt_scan, null: false, foreign_key: { on_delete: :cascade }
      t.references :envelope, foreign_key: { on_delete: :nullify }
      t.integer :position, null: false, default: 0
      t.string :name, null: false
      t.integer :amount_cents, null: false
      t.timestamps
    end

    # Spends recorded from a scan point back at it (one spend per envelope).
    add_reference :spends, :receipt_scan, foreign_key: { on_delete: :nullify }

    # Coach turns can carry a receipt card.
    add_reference :coach_messages, :receipt_scan, foreign_key: { on_delete: :nullify }

    # Private per-member inbound address: receipts+<token>@<mail domain>.
    add_column :memberships, :receipt_email_token, :string
    add_index :memberships, :receipt_email_token, unique: true
  end
end
