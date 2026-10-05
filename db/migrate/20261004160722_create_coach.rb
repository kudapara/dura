class CreateCoach < ActiveRecord::Migration[8.1]
  def change
    create_table :coach_messages do |t|
      t.references :household, null: false, foreign_key: { on_delete: :cascade }
      t.references :user, null: false, foreign_key: { on_delete: :cascade }
      t.string :role, null: false
      t.text :content, null: false, default: ""
      t.integer :tokens, null: false, default: 0
      t.string :status, null: false, default: "done"
      t.timestamps
    end
    add_index :coach_messages, [ :household_id, :user_id, :created_at ]
    add_check_constraint :coach_messages, "role IN ('user','assistant')", name: "coach_messages_role"

    create_table :insights do |t|
      t.references :household, null: false, foreign_key: { on_delete: :cascade }, index: false
      t.date :period_start, null: false
      t.text :content, null: false
      t.datetime :generated_at, null: false
      t.datetime :dismissed_at
      t.timestamps
    end
    add_index :insights, [ :household_id, :period_start ], unique: true
  end
end
