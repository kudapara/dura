# Legal E-8 (POPIA s69(3)): product news emails (AnnouncementsMailer) carry a
# one-click "Don't send me Dura news" link. null = gets news (the default for
# every existing and new user); set by that link or the Settings toggle.
class AddNewsOptedOutAtToUsers < ActiveRecord::Migration[8.1]
  def change
    add_column :users, :news_opted_out_at, :datetime
  end
end
