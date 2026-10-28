# Legal 5.6 Q-6 (Nick: adopt, in-app only): members see "<name> turned on AI
# for <household>" the next time they open the household, until they dismiss
# it. This is when they last dismissed it; nil = since they joined.
class AddAiNoticeSeenAtToMemberships < ActiveRecord::Migration[8.1]
  def change
    add_column :memberships, :ai_notice_seen_at, :datetime
  end
end
