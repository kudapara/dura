# A person's choice for one category of notification (Notifications::CATEGORIES).
# No row means the default: push on, no options.
class NotificationPreference < ApplicationRecord
  belongs_to :user

  validates :category, inclusion: { in: ->(_) { Notifications::CATEGORIES.keys } }
  validates :category, uniqueness: { scope: :user_id }

  def self.for(user, category)
    user.notification_preferences.find { |p| p.category == category.to_s } ||
      new(user: user, category: category.to_s)
  end
end
