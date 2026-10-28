class ConsentsMailer < ApplicationMailer
  # The copy of what someone agreed to (Legal 5.3): the exact text of the
  # current version, the date and time, and a link to change it in Settings.
  # Sent by Consents::Grant. Visa users with a placeholder address have
  # nowhere to receive it; they get the on-screen copy instead.
  def copy(user, kinds, agreed_at)
    @user = user
    @kinds = Array(kinds).map(&:to_s) & Consent::KINDS
    @agreed_at = agreed_at.utc
    return unless user.reachable_by_email? && @kinds.any?

    @version = Consent::VERSION
    @text = Consent.text(@version)
    @settings_url = agreement_url
    mail to: user.email_address, subject: "Your Dura agreement (version #{@version})"
  end

  helper_method def agreed_at_label
    @agreed_at.strftime("%-d %B %Y at %H:%M UTC")
  end
end
