module Notifications
  # Quiet hours are over for this person: send what was held, as one push.
  # One of these is queued per held row; the first to run takes them all.
  class MorningJob < ApplicationJob
    queue_as :default

    def perform(user_id, now: Time.current)
      user = User.find_by(id: user_id) or return
      Push.deliver_held(user, now: now)
    end
  end
end
