class BillRemindersMailer < ApplicationMailer
  # One nudge for one person: the due dates that just came into range. Every
  # recipient rule is re-checked at send time (they may have turned reminders
  # off since the job ran), so a mail that shouldn't go out has no recipient.
  def reminder(user, household, reminders)
    @user, @household = user, household
    @reminders = Array(reminders)
    @test = false
    return unless deliverable?

    @when_text = when_text
    @items = @reminders.map { |reminder| { occurrence: occurrence_for(reminder), reminder: reminder.is_a?(BillReminder) ? reminder : nil } }
    @url = bills_url
    @unsubscribe_url = bill_reminder_unsubscribe_url(token: user.generate_token_for(:bill_reminder_unsubscribe))
    headers["List-Unsubscribe"] = "<#{@unsubscribe_url}>"
    headers["List-Unsubscribe-Post"] = "List-Unsubscribe=One-Click"
    mail to: user.email_address, subject: subject_line
  end

  # The "send me a test" button. Same look, never a real due date.
  def test_message(user, household, occurrences)
    @user, @household = user, household
    @reminders = Array(occurrences).map { |occurrence| occurrence }
    @test = true
    @when_text = "soon"
    @items = Array(occurrences).map { |occurrence| { occurrence: occurrence, reminder: nil } }
    @url = bills_url
    @unsubscribe_url = bill_reminder_unsubscribe_url(token: user.generate_token_for(:bill_reminder_unsubscribe))
    return unless user.reachable_by_email? && household.memberships.exists?(user: user)

    headers["List-Unsubscribe"] = "<#{@unsubscribe_url}>"
    headers["List-Unsubscribe-Post"] = "List-Unsubscribe=One-Click"
    mail to: user.email_address, subject: "Test: your Dura bill reminder", template_name: "reminder"
  end

  private
    def deliverable?
      !@user.disabled? && @user.bill_reminders_subscribed? && @user.reachable_by_email? &&
        @household.memberships.exists?(user: @user)
    end

    def occurrence_for(reminder) = reminder.respond_to?(:bill_occurrence) ? reminder.bill_occurrence : reminder

    def when_text
      days = @reminders.map { |reminder| (occurrence_for(reminder).due_on - @household.today).to_i }.min
      return "today" if days.nil? || days <= 0
      days == 1 ? "tomorrow" : "in #{days} days"
    end

    def subject_line
      if @reminders.one?
        "#{occurrence_for(@reminders.first).bill.name} is due #{@when_text}"
      else
        "#{@reminders.size} bills are due #{@when_text}"
      end
    end
end
