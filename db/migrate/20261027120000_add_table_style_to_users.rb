# How the table looks to one person (BRIEF R1): a per-user display preference
# that follows them into every household, pockets included. Scattered (today's
# tilted cards) stays the default, so existing users see no change. "groups" is
# accepted now and renders as Neat until the Groups style ships.
class AddTableStyleToUsers < ActiveRecord::Migration[8.1]
  def change
    add_column :users, :table_style, :string, null: false, default: "scattered"
    add_check_constraint :users, "table_style IN ('scattered', 'neat', 'list', 'groups')", name: "users_table_style"
  end
end
