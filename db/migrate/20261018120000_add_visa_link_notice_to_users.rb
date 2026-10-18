# Legal L2 (no silent link): which link notice a user agreed to, and when.
# Written together with visa_sub, by Visa::Link only.
class AddVisaLinkNoticeToUsers < ActiveRecord::Migration[8.1]
  def change
    add_column :users, :visa_linked_at, :datetime
    add_column :users, :visa_link_notice_version, :string
  end
end
