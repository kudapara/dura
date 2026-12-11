# A savings goal already lives on the envelope (goal_cents, goal_name): the
# envelope's own balance is the progress, so a contribution is an ordinary
# move and undoing that move drops progress with no extra bookkeeping. These
# two dates complete it: when the target should be reached (goal_due_on) and
# when the plan started (goal_set_on), which is what makes "ahead or behind"
# a straight line instead of a guess.
class AddGoalDatesToEnvelopes < ActiveRecord::Migration[8.1]
  def change
    add_column :envelopes, :goal_due_on, :date
    add_column :envelopes, :goal_set_on, :date

    # Existing goals start their straight line at the envelope's own date: it
    # is the only honest lower bound we have. Being early in that line reads
    # as "behind", never a false "ahead".
    reversible do |dir|
      dir.up { execute "UPDATE envelopes SET goal_set_on = created_at::date WHERE goal_cents > 0" }
    end
  end
end
