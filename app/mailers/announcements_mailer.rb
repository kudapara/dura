# One-off product announcements. Not periodic: each send is run by hand with
# `bin/rails announcements:product_update_2026_10` (dry run by default).
class AnnouncementsMailer < ApplicationMailer
  PRODUCT_UPDATE_2026_10 = "product_update_2026_10".freeze

  # Everyone who can get email: enabled accounts with a real address (Visa
  # placeholder addresses can't receive mail).
  def self.recipients
    User.enabled.order(:id).select(&:reachable_by_email?)
  end

  # Arrange, table styles and Groups (PRs #28-#30). Re-checks the recipient at
  # send time; `reply_to` is passed by whoever runs the send, so replies reach
  # a person rather than the noreply sender.
  def product_update_2026_10(user, reply_to:)
    @user = user
    return if user.disabled? || !user.reachable_by_email?

    @name = user.first_name.presence || "there"
    @url = arrangement_url
    @img = "#{root_url}email/updates/2026-10/"
    mail to: user.email_address, reply_to: reply_to, subject: "You can move your envelopes now"
  end
end
