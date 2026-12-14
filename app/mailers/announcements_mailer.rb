# One-off product announcements ("Dura news"). Not periodic: each send is run
# by hand with `bin/rails announcements:<name>` (dry run by default).
#
# Legal E-8 / POPIA s69(3): every news email must offer a way to stop them.
# Build each one with `news_mail`, which refuses opted-out users at send time,
# sets the List-Unsubscribe headers and hands the layout the
# "Don't send me Dura news" link (it renders in the footer of both parts).
class AnnouncementsMailer < ApplicationMailer
  PRODUCT_UPDATE_2026_10 = "product_update_2026_10".freeze
  PRODUCT_UPDATE_2026_12 = "product_update_2026_12".freeze

  # Everyone who can get email and still wants news: enabled accounts with a
  # real address (Visa placeholder addresses can't receive mail) that haven't
  # opted out.
  def self.recipients
    User.enabled.news_subscribed.order(:id).select(&:reachable_by_email?)
  end

  # Arrange, table styles and Groups (PRs #28-#30). `reply_to` is passed by
  # whoever runs the send, so replies reach a person rather than the noreply
  # sender.
  def product_update_2026_10(user, reply_to:)
    @name = user.first_name.presence || "there"
    @url = arrangement_url
    @img = "#{root_url}email/updates/2026-10/"
    news_mail user, reply_to: reply_to, subject: "You can move your envelopes now"
  end

  # The redesign: new brand, the five places, one-step spend, your own colours.
  # Send it once the redesign is live in production, not before: it tells
  # people what they will see the next time they open Dura.
  def product_update_2026_12(user, reply_to:)
    @name = user.first_name.presence || "there"
    @url = root_url
    @img = "#{root_url}email/updates/2026-12/"
    news_mail user, reply_to: reply_to, subject: "Dura has a new look"
  end

  private
    # Re-checks the recipient rule at send time (they may have opted out, or
    # been disabled, since the dry run) and sends nothing if it fails.
    def news_mail(user, **options)
      @user = user
      return if user.disabled? || !user.reachable_by_email? || !user.news_subscribed?

      @news_unsubscribe_url = news_unsubscribe_url(token: user.generate_token_for(:news_unsubscribe))
      headers["List-Unsubscribe"] = "<#{@news_unsubscribe_url}>"
      headers["List-Unsubscribe-Post"] = "List-Unsubscribe=One-Click"
      mail to: user.email_address, **options
    end
end
