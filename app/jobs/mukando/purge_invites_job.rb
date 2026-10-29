module Mukando
  # D-3 / R50: unaccepted invites are deleted 30 days after they were sent.
  # Hourly (config/recurring.yml); logs a count only.
  class PurgeInvitesJob < ApplicationJob
    queue_as :default

    def perform
      purged = Invite.purge_lapsed!
      Rails.logger.info({ event: "mukando.invites.purged", count: purged }.to_json) if purged.positive?
      purged
    end
  end
end
