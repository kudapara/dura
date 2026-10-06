class AddTourToUsers < ActiveRecord::Migration[8.1]
  def up
    add_column :users, :tour_seen_at, :datetime
    add_column :users, :tour_dismissed_at, :datetime
    add_column :users, :tour_completed_at, :datetime
    # People already using Dura skip the welcome; they can start it from Settings.
    execute "UPDATE users SET tour_seen_at = NOW(), tour_dismissed_at = NOW()"
  end

  def down
    remove_column :users, :tour_completed_at
    remove_column :users, :tour_dismissed_at
    remove_column :users, :tour_seen_at
  end
end
