# Sends one announcement to everyone who should get it, once each. It does the
# same as `bin/rails announcements:<name> SEND=1`, for when nobody has a
# console: a migration enqueues it on deploy (SendTheRedesignAnnouncement).
#
# Each send is remembered in the cache for 90 days under the same key the rake
# task uses, so a retry, a second enqueue or a later rake run skips people who
# already have it. One person's failure does not stop the rest.
#
# Replies go to ANNOUNCEMENTS_REPLY_TO when it is set, otherwise to the
# sender (MAILER_FROM).
class Announcements::SendJob < ApplicationJob
  queue_as :default

  def perform(name)
    raise ArgumentError, "unknown announcement #{name}" unless AnnouncementsMailer.action_methods.include?(name)

    reply_to = ENV["ANNOUNCEMENTS_REPLY_TO"].presence
    counts = Hash.new(0)
    AnnouncementsMailer.recipients.each do |user|
      key = "announcements/#{name}/user/#{user.id}"
      next counts[:skipped] += 1 if Rails.cache.exist?(key)

      message = AnnouncementsMailer.public_send(name, user, reply_to: reply_to).deliver_now
      if message&.message_id
        Rails.cache.write(key, Time.current.iso8601, expires_in: 90.days)
        counts[:sent] += 1
      else
        counts[:undeliverable] += 1
      end
    rescue StandardError => e
      counts[:failed] += 1
      Rails.logger.error({ event: "announcements.failed", name: name, user_id: user.id, error: e.class.name }.to_json)
    end
    Rails.logger.info({ event: "announcements.sent", name: name, **counts }.to_json)
    counts
  end
end
