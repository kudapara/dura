# Sends the "Dura has a new look" email when the redesign is deployed, because
# nobody has a console to run the rake task.
#
# Production only. The job is queued for twenty minutes after this runs: the
# migration happens while the new release boots, and the email should arrive
# once that release is serving. If the deploy is rolled back, the old code has
# no such job and nothing is sent.
class SendTheRedesignAnnouncement < ActiveRecord::Migration[8.1]
  def up
    return unless Rails.env.production?

    Announcements::SendJob.set(wait: 20.minutes).perform_later(AnnouncementsMailer::PRODUCT_UPDATE_2026_12)
  end

  def down
  end
end
