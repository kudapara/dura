# Per-user look (docs/brand/BRAND.md): the accent theme, light/dark/system
# appearance and a reduce-motion switch. Display only, like table_style: one
# member's choice never changes what another member sees.
class AddAppearanceToUsers < ActiveRecord::Migration[8.1]
  def change
    add_column :users, :accent, :string, null: false, default: "jacaranda"
    add_column :users, :appearance, :string, null: false, default: "system"
    add_column :users, :motion, :string, null: false, default: "system"
    add_check_constraint :users, "accent IN ('jacaranda', 'kariba', 'baobab', 'msasa', 'flamelily', 'maize', 'ink')", name: "users_accent"
    add_check_constraint :users, "appearance IN ('system', 'light', 'dark')", name: "users_appearance"
    add_check_constraint :users, "motion IN ('system', 'reduced')", name: "users_motion"
  end
end
