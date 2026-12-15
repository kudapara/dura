# One-off announcement sends. Dry run by default; nothing is sent without SEND=1.
#
#   bin/rails announcements:product_update_2026_12 REPLY_TO="Name <addr>"                 # dry run: list recipients
#   bin/rails announcements:product_update_2026_12 REPLY_TO="Name <addr>" ONLY=1 SEND=1    # send to user ids 1 only
#   bin/rails announcements:product_update_2026_12 REPLY_TO="Name <addr>" SEND=1           # everyone not sent yet
#
# Each successful send is remembered in the cache for 90 days, so a re-run
# (after a failure part-way) skips people who already have it.
namespace :announcements do
  send_announcement = lambda do |name|
    reply_to = ENV["REPLY_TO"].to_s.strip
    abort "REPLY_TO is required (who replies go to)." if reply_to.empty?

    only = ENV["ONLY"].to_s.split(",").map(&:strip).reject(&:empty?).map(&:to_i)
    users = AnnouncementsMailer.recipients
    users = users.select { |u| only.include?(u.id) } if only.any?
    send_now = ENV["SEND"] == "1"
    key = ->(u) { "announcements/#{name}/user/#{u.id}" }

    puts "#{send_now ? "SENDING" : "DRY RUN"}: #{users.size} recipient(s)"
    users.each do |u|
      if Rails.cache.exist?(key.(u))
        puts "skip   user #{u.id} (already sent)"
        next
      end
      unless send_now
        puts "would  user #{u.id}"
        next
      end
      message = AnnouncementsMailer.public_send(name, u, reply_to: reply_to).deliver_now
      if message&.message_id
        Rails.cache.write(key.(u), Time.current.iso8601, expires_in: 90.days)
        puts "sent   user #{u.id} #{message.message_id}"
      else
        puts "none   user #{u.id} (not deliverable at send time)"
      end
    end
  end

  desc "Send the Oct 2026 product update (Arrange, table styles, Groups)"
  task product_update_2026_10: :environment do
    send_announcement.(AnnouncementsMailer::PRODUCT_UPDATE_2026_10)
  end

  desc "Send the Dec 2026 product update (the redesign). Only once it is live in production."
  task product_update_2026_12: :environment do
    send_announcement.(AnnouncementsMailer::PRODUCT_UPDATE_2026_12)
  end
end
