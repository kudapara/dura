# The flat rebrand retired the tilted "scattered" cards, which made Scattered
# and Neat the same grid. Both become "grid"; the styles are now grid, list
# and groups.
class FoldTableStylesIntoGrid < ActiveRecord::Migration[8.1]
  def up
    remove_check_constraint :users, name: "users_table_style"
    execute "UPDATE users SET table_style = 'grid' WHERE table_style IN ('scattered', 'neat')"
    change_column_default :users, :table_style, from: "scattered", to: "grid"
    add_check_constraint :users, "table_style IN ('grid', 'list', 'groups')", name: "users_table_style"
  end

  def down
    remove_check_constraint :users, name: "users_table_style"
    execute "UPDATE users SET table_style = 'neat' WHERE table_style = 'grid'"
    change_column_default :users, :table_style, from: "grid", to: "scattered"
    add_check_constraint :users, "table_style IN ('scattered', 'neat', 'list', 'groups')", name: "users_table_style"
  end
end
