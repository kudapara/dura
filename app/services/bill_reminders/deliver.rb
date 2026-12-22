module BillReminders
  # Sends one person's nudges for one household, once per (due date, person,
  # channel, nudge). The bill_reminders unique index is the claim, so a
  # retried job, a second worker or a repeated scheduler tick can never nudge
  # twice. Email goes through the mailer (which re-checks the opt-out at send
  # time, like the weekly digest); push goes to every PWA install of that
  # person.
  #
  # Nothing here reads a pocket's records for anyone but its owner: the caller
  # only runs for members of the household, and a pocket has one member.
  class Deliver
    def self.call(household:, user:, nudges: [])
      new(household, user, nudges).call
    end

    # The "send me a test" button: no claim row, both channels, no actions.
    def self.test(household:, user:)
      new(household, user, []).test
    end

    def initialize(household, user, nudges)
      @household = household
      @user = user
      @nudges = nudges
    end

    def call
      return unless deliverable?

      inbox(@nudges)
      deliver_email(@nudges)
      deliver_push(@nudges)
      remaining = snoozed_pending.reject { |row| @nudges.any? { |nudge| nudge.occurrence.id == row.bill_occurrence_id } }
      deliver_push(remaining.map { |row| Schedule::Nudge.new(occurrence: row.bill_occurrence, kind: row.kind) }, existing: true)
    end

    def test
      occurrences = Bills::Month.new(@household).prepare!.due_soon.first(3)
      BillRemindersMailer.test_message(@user, @household, occurrences).deliver_later if @user.reachable_by_email?
      subscriptions = subscriptions_for_push
      if subscriptions.any?
        payload = push_payload(title: "Dura test nudge", body: "Reminders are on. This is what a bill nudge looks like.",
          url: bills_url, tag: "dura-test")
        subscriptions.each do |subscription|
          WebPush.deliver(subscription, payload)
        rescue WebPush::Error
          next
        end
      end
    end

    private
      def deliverable?
        !@user.disabled? && @user.bill_reminders_subscribed? && @household.memberships.exists?(user: @user)
      end

      # The same nudge in the inbox, where it waits until the bill is paid.
      # A later nudge for the same due date brings the row back to the top.
      def inbox(nudges)
        nudges.each do |nudge|
          row = Notifications::Inbox.bump(user: @user, kind: Notifications::Kinds::BillDue, subject: nudge.occurrence, household: @household)
          Notifications::Live.announce(row)
        end
      end

      def deliver_email(nudges)
        return if nudges.empty? || !@user.reachable_by_email?

        rows = []
        rows = claim(nudges, "email")
        return if rows.empty?

        BillRemindersMailer.reminder(@user, @household, rows).deliver_later
      rescue StandardError
        BillReminder.where(id: rows.map(&:id)).delete_all
        raise
      end

      def deliver_push(nudges, existing: false)
        return if nudges.empty?

        subscriptions = subscriptions_for_push
        return if subscriptions.empty?

        nudges.each do |nudge|
          row = existing ? BillReminder.find_by!(bill_occurrence: nudge.occurrence, user: @user, channel: "push", kind: nudge.kind) : claim([ nudge ], "push").first
          next unless row

          delivered = subscriptions.count do |subscription|
            WebPush.deliver(subscription, push_payload_for(nudge, row))
            true
          rescue WebPush::Gone
            subscription.destroy
            false
          rescue WebPush::Error
            false
          end
          if delivered.zero?
            row.destroy
          else
            row.update!(sent_at: Time.current, snoozed_on: nil)
          end
        end
      end

      def subscriptions_for_push = @user.web_push_subscriptions.recent_first.to_a

      def snoozed_pending
        BillReminder.where(user: @user, household: @household, channel: "push", sent_at: nil)
          .where(snoozed_on: ..@household.today).includes(bill_occurrence: :bill).select do |row|
            row.bill_occurrence.bill && !row.bill_occurrence.bill.archived? && row.bill_occurrence.open?
          end
      end

      # Create the claim rows, skipping ones another run already holds.
      def claim(nudges, channel)
        nudges.filter_map do |nudge|
          BillReminder.create!(household: @household, user: @user, bill_occurrence: nudge.occurrence,
            channel: channel, kind: nudge.kind)
        rescue ActiveRecord::RecordNotUnique
          nil
        end
      end

      def push_payload_for(nudge, row)
        occurrence = nudge.occurrence
        days = (occurrence.due_on - @household.today).to_i
        when_text = days.zero? ? "due today" : days == 1 ? "due tomorrow" : "due in #{days} days"
        push_payload(
          title: "#{occurrence.bill.name} #{when_text}#{", and the envelope is short" if occurrence.short?}",
          body: push_body(occurrence),
          url: pay_bill_occurrence_path(occurrence.bill, occurrence),
          tag: "bill-reminder-#{row.id}",
          actions: [
            { action: "paid", title: "Paid", url: pay_bill_occurrence_path(occurrence.bill, occurrence) },
            { action: "snooze", title: "Snooze", url: bill_reminder_snooze_path(token: row.generate_token_for(:snooze)) }
          ]
        )
      end

      # A lock screen is visible to anyone near the phone, so by default the
      # body carries no money: the title already has the bill name and the
      # timing. The amount is opt-in (Harvey 4.3), the same call the calendar
      # feed makes by hiding amounts unless the member turns them on.
      def push_body(occurrence)
        return "#{@household.format_money(occurrence.remaining_cents)} still due · #{occurrence.bill.envelope.label}" if @user.bill_reminder_show_amounts

        "Due #{occurrence.due_on.strftime("%-d %b")} · #{occurrence.bill.envelope.label}"
      end

      def push_payload(title:, body:, url:, tag:, actions: [])
        { title: title, body: body, url: url, tag: tag, actions: actions }.to_json
      end

      def bills_url = Rails.application.routes.url_helpers.bills_url(host: default_host)
      def pay_bill_occurrence_path(bill, occurrence) = Rails.application.routes.url_helpers.pay_bill_occurrence_path(bill, occurrence)
      def bill_reminder_snooze_path(token:) = Rails.application.routes.url_helpers.bill_reminder_snooze_path(token: token)
      def default_host = Rails.application.routes.default_url_options[:host] || "durafinance.co.zw"
  end
end
