module Visa
  # Attaches a Visa account to a Dura account. Only called after the person
  # pressed "Link my account" on the link notice (Legal L2). attach! is the
  # only code that writes users.visa_sub, so every link records the notice
  # version they agreed to and when.
  #
  #   Link.call(user:, sub:)                   Settings: signed in to both, so
  #                                            ownership is proven; emails need not match
  #   Link.confirm_email(user:, sub:, email:)  verified-email offer from sign-in;
  #                                            re-checks everything, time has passed
  #   Link.sign_up(sub:, email:, first_name:)  someone new: a Dura account linked
  #                                            from the start
  module Link
    TAKEN = "That Visa is already linked to another Dura account.".freeze
    LINKED_ELSEWHERE = "Your Dura account is already linked to a different Visa.".freeze
    EMAIL_TAKEN = "A Dura account with this email already exists. " \
      "Sign in with your email, then link your Visa from Settings.".freeze

    module_function

    def call(user:, sub:)
      if (reason = refusal(user, sub))
        raise Refused, reason
      end
      return user if user.visa_sub == sub

      attach!(user, sub)
    end

    def confirm_email(user:, sub:, email:)
      raise Refused, Resolve::UNMATCHED unless email.present? && email == user.email_address
      raise Refused, Resolve::DISABLED if user.disabled?
      call(user: user, sub: sub)
    end

    def sign_up(sub:, email:, first_name:)
      raise Refused, TAKEN if User.exists?(visa_sub: sub)

      User.transaction do
        user = User.create!(
          email_address: email.presence || User.visa_placeholder_email(sub),
          first_name: first_name,
          # password_digest is NOT NULL during dual-run; nobody knows this one.
          password: SecureRandom.base58(32)
        )
        # They agreed on the notice and are making the account; no "now linked" email.
        attach!(user, sub, notify: false)
      end
    rescue ActiveRecord::RecordInvalid
      raise Refused, EMAIL_TAKEN
    end

    # Why this signed-in user can't link this Visa, or nil if they can.
    def refusal(user, sub)
      return "Visa didn't say who you are. Please try again." if sub.blank?
      return if user.visa_sub == sub
      return LINKED_ELSEWHERE if user.visa_sub.present?
      TAKEN if User.where(visa_sub: sub).where.not(id: user.id).exists?
    end

    def attach!(user, sub, notify: true)
      now = Time.current
      # Columns only: linking must not fail on unrelated validation drift in an old record.
      user.update_columns(visa_sub: sub, visa_linked_at: now, visa_link_notice_version: Visa::LINK_NOTICE_VERSION, updated_at: now)
      VisaMailer.linked(user).deliver_later if notify
      Notifications.publish(:visa_linked, subject: user, params: { at: now.to_i.to_s }) if notify
      user
    rescue ActiveRecord::RecordNotUnique
      raise Refused, TAKEN
    end
  end
end
