class AddMagicLoginUsedAtToUsers < ActiveRecord::Migration[8.1]
  def change
    add_column :users, :magic_login_used_at, :datetime
  end
end
