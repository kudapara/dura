class CreateHouseholds < ActiveRecord::Migration[8.1]
  def change
    add_column :users, :first_name, :string, null: false, default: ""
    add_column :users, :sound_enabled, :boolean, null: false, default: true

    create_table :households do |t|
      t.string :name, null: false
      t.string :currency_code, null: false, default: "USD"
      t.string :currency_symbol, null: false, default: "$"
      t.string :time_zone, null: false, default: "Africa/Harare"
      t.integer :month_start_day, null: false, default: 1
      t.boolean :demo, null: false, default: false
      t.string :join_code
      t.datetime :join_code_expires_at
      t.timestamps
    end
    add_index :households, :join_code, unique: true
    add_check_constraint :households, "month_start_day BETWEEN 1 AND 28", name: "households_month_start_day_range"

    create_table :memberships do |t|
      t.references :household, null: false, foreign_key: { on_delete: :cascade }
      t.references :user, null: false, foreign_key: { on_delete: :cascade }
      t.string :role, null: false, default: "member"
      t.timestamps
    end
    add_index :memberships, [ :household_id, :user_id ], unique: true
    add_check_constraint :memberships, "role IN ('owner','member')", name: "memberships_role"

    create_table :invitations do |t|
      t.references :household, null: false, foreign_key: { on_delete: :cascade }
      t.string :email, null: false
      t.string :token, null: false
      t.datetime :expires_at, null: false
      t.datetime :accepted_at
      t.references :invited_by, null: false, foreign_key: { to_table: :users, on_delete: :cascade }
      t.timestamps
    end
    add_index :invitations, :token, unique: true
  end
end
