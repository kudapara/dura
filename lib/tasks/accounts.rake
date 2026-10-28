# Account closures (Legal E-6, see Users::Closure). Dry run by default: it
# lists every account waiting to be closed and what closing it will do.
#
#   bin/rails accounts:closures            # dry run: list only
#   bin/rails accounts:closures APPLY=1    # close the ones that are due now
#
# Prints ids and counts only, never names or addresses. The hourly
# CloseAccountsJob does the APPLY run on its own; this is for checking it.
namespace :accounts do
  desc "List accounts waiting to be closed (dry run unless APPLY=1, which closes the due ones)"
  task closures: :environment do
    apply = ENV["APPLY"] == "1"
    now = Time.current
    pending = Users::Closure.pending.order(:closure_requested_at, :id).to_a
    due = pending.count { Users::Closure.due_at(it) <= now }
    puts "#{apply ? "APPLYING" : "DRY RUN"}: #{pending.size} account(s) waiting to be closed, #{due} due now"
    pending.each do |user|
      due_at = Users::Closure.due_at(user)
      puts [
        "user #{user.id}",
        "asked #{user.closure_requested_at.utc.iso8601}",
        "#{due_at <= now ? "DUE" : "closes"} #{due_at.utc.iso8601}",
        "delete households #{Users::Closure.sole_member_households(user).map(&:id).inspect}",
        "pocket #{user.pocket&.id.inspect}",
        "leave households #{(user.households.shared.map(&:id) - Users::Closure.sole_member_households(user).map(&:id)).inspect}",
        "owner must hand over #{Users::Closure.ownership_blockers(user).map(&:id).inspect}"
      ].join("  ")
    end
    next unless apply

    closed = CloseAccountsJob.perform_now(now: now)
    puts "closed #{closed} account(s), #{Users::Closure.pending.count} still waiting"
  end
end
