module Notifications
  # Inbox rows are kept for 90 days (Privacy Notice, section 8).
  class PruneJob < ApplicationJob
    queue_as :default

    def perform = Notification.prune
  end
end
