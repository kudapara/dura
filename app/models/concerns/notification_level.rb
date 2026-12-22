# A person's choice for one household or one savings group: what it may send
# to their phone, and a timed mute on top ("for an hour", "until tomorrow").
module NotificationLevel
  extend ActiveSupport::Concern

  LEVELS = %w[all needs_me none].freeze

  included do
    validates :notifications_level, inclusion: { in: LEVELS }
  end

  def notifications_muted?(now = Time.current) = notifications_muted_until.present? && notifications_muted_until > now
end
