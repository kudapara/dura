# N8: a pending loan request shows as a notice on the approver's table (the AI
# notice pattern) until they act on it or dismiss it. This is when they last
# dismissed it; requests made after it show again. nil = never dismissed.
class AddLoanNoticeSeenAtToMemberships < ActiveRecord::Migration[8.1]
  def change
    add_column :memberships, :loan_notice_seen_at, :datetime
  end
end
