# The December 2026 redesign moved almost everything. Everyone who already has
# an account is shown around once more: `tour_version` 1 marks them, new
# accounts start on 2 (Tour::VERSION). The "Learn the table" checklist comes
# back too, except for people who finished it (they would get the sticker
# moment again).
class RestartTourForTheRedesign < ActiveRecord::Migration[8.1]
  def up
    add_column :users, :tour_version, :integer, null: false, default: 1
    change_column_default :users, :tour_version, from: 1, to: 2
    execute "UPDATE users SET tour_seen_at = NULL"
    execute "UPDATE users SET tour_dismissed_at = NULL WHERE tour_completed_at IS NULL"
  end

  def down
    remove_column :users, :tour_version
  end
end
