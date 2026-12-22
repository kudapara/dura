# What Dura tells people, and how (docs/brainstorms/2026-12-21-notifications-design.md).
#
#   Notifications.publish(:spend_recorded, subject: entry, actor: user, household: household)
#
# The caller names a kind and a record. It cannot pass words: every line a
# person reads is written by the kind, and a push only ever carries a fixed
# template (a lock screen is public). Who is told, bundling, the person's
# settings, quiet hours and the daily cap all happen behind this one call
# (Notifications::FanOutJob, then Notifications::DeliverJob).
module Notifications
  Category = Data.define(:key, :label, :hint)

  # The switches a person has. Bill reminders keep their own controls and
  # schedule (BillReminders) and share the inbox. Account and security
  # notices have no switch: they are always sent.
  CATEGORIES = [
    Category.new("needs_you", "Things that need you", "A loan request to approve, the answer to yours, a receipt ready to check, a savings group entry to confirm."),
    Category.new("money", "Money on the table", "When someone else records a spend or cashes in, an envelope runs out, or a goal is reached."),
    Category.new("dates", "Dates", "The day income is expected, a loan payment that is due, a savings group contribution day."),
    Category.new("shopping", "Shopping lists", "Items added to a list while you are in the shop."),
    Category.new("coach", "Coach and recaps", "The weekly check-in, a note from the coach, a month's recap, and a nudge when nothing has been recorded for a while.")
  ].index_by(&:key).freeze

  SECURITY = Category.new("security", "Account and security", "Always sent.")

  # Activity pushes a person gets in a day before the rest stay in the inbox.
  DAILY_CAP = 8

  class << self
    def kinds
      @kinds ||= [
        Kinds::SpendRecorded, Kinds::CashIn, Kinds::LoanRequested, Kinds::LoanAnswered, Kinds::ReceiptRead, Kinds::BillDue,
        Kinds::IncomeExpected, Kinds::LoanInstalmentDue, Kinds::LoanInstalmentMissed,
        Kinds::EnvelopeRanOut, Kinds::GoalReached, Kinds::ListItemsAdded,
        Kinds::MukandoConfirm, Kinds::MukandoDisputed, Kinds::MukandoSwapOffered, Kinds::MukandoKeeperOffered,
        Kinds::MukandoContributionDue, Kinds::MukandoPayoutNext,
        Kinds::NewSignIn, Kinds::ApiTokenCreated, Kinds::PasswordChanged, Kinds::VisaLinked,
        Kinds::MemberJoined, Kinds::MemberRemoved, Kinds::OwnershipMoved,
        Kinds::WeeklyCheckIn, Kinds::CoachHeadsUp, Kinds::RecapReady, Kinds::NothingRecorded
      ].index_by(&:key).freeze
    end

    def kind(key) = kinds[key.to_s]

    # After a commit: tell the people this concerns. Never raises into the
    # caller, since a notification must not undo the thing it reports.
    #
    # A household kind needs its household. A savings group kind and a kind
    # about the person's own account have none: who is told comes from the
    # record itself.
    def publish(kind, subject:, household: nil, actor: nil, params: {})
      klass = self.kind(kind) or raise ArgumentError, "unknown notification kind #{kind.inspect}"
      return if klass.scope == :household && household.nil?
      return if household&.demo?

      FanOutJob.perform_later(klass.key, subject, household&.id, actor&.id, params.stringify_keys)
    rescue StandardError => e
      Rails.error.report(e, handled: true, context: { notification: kind.to_s })
      nil
    end

    # A ledger entry that just committed (Ledger::Base). Undos and the kinds
    # nobody is told about yet publish nothing.
    def ledger(entry, actor:)
      return if entry.reversal?

      case entry.kind
      when "spend"
        publish(:spend_recorded, subject: entry, household: entry.household, actor: actor)
        envelopes_emptied(entry, actor: actor)
      when "cash_in" then publish(:cash_in, subject: entry, household: entry.household, actor: actor)
      when "move" then envelopes_emptied(entry, actor: actor)
      end
    end

    # An envelope this entry took to nothing, or one that started spending
    # another's cash. The kind's key holds it to once per envelope per month.
    def envelopes_emptied(entry, actor:)
      household = entry.household
      month = household.month_range.begin.strftime("%Y-%m")
      household.envelopes.where(id: entry.envelope_postings.map(&:account_id)).each do |envelope|
        taken = entry.amount_for(envelope)
        next unless taken.negative? && !envelope.piggy?
        next unless envelope.balance_cents <= 0 && (envelope.balance_cents - taken).positive?
        publish(:envelope_ran_out, subject: envelope, household: household, actor: actor, params: { month: month })
      end
      spend = entry.spend
      if spend&.borrowed?
        publish(:envelope_ran_out, subject: spend.budget_envelope, household: household, actor: actor,
          params: { month: month, lender_id: spend.cash_envelope_id })
      end
    end

    # Whether the ledger's own "Tari added a spend" toast is replaced by the
    # notification's (so a person sees one, not two).
    def covers?(entry) = !entry.reversal? && %w[spend cash_in].include?(entry.kind)

    # For the bell and the home screen icon: how many things wait on this
    # person (read or not, until they are dealt with), and whether anything
    # else is new. The number is only ever the first.
    Badge = Data.define(:needs_you, :unread) do
      def any? = needs_you.positive? || unread
    end

    def badge(user)
      rows = user.notifications.known.newest_first.limit(100).includes(:subject, :actor, :household).select(&:visible?)
      Badge.new(needs_you: rows.count(&:needs_you?), unread: rows.any?(&:unread?))
    end
  end
end
