# Preview at /rails/mailers/notifications_mailer. Nothing is saved.
class NotificationsMailerPreview < ActionMailer::Preview
  def waiting
    household = Household.shared.first || Household.first
    user, other = household.users.order(:id).first(2)
    loan = Loan.new(id: 0, household: household, kind: "personal", status: "pending", requested_by: other || user,
      borrower: other || user, principal_cents: 50_00)
    NotificationsMailer.waiting(Notification.new(id: 0, user: user, household: household, kind: "loan_requested",
      subject: loan, key: "preview", bumped_at: Time.current))
  end
end
