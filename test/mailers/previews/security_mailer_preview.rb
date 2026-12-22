# Preview at /rails/mailers/security_mailer. Nothing is saved.
class SecurityMailerPreview < ActionMailer::Preview
  def alert
    user = User.take
    SecurityMailer.alert(Notification.new(user: user, kind: "new_sign_in", key: "preview", bumped_at: Time.current))
  end

  def removed
    SecurityMailer.removed(User.take, Household.shared.first || Household.first)
  end

  def closure_requested
    SecurityMailer.closure_requested(User.take)
  end
end
