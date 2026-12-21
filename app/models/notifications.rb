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

  # The switches a person has. Bill reminders ("dates") keep their own
  # controls and schedule (BillReminders); they share the inbox.
  CATEGORIES = [
    Category.new("needs_you", "Things that need you", "A loan request to approve, the answer to yours, a receipt ready to check."),
    Category.new("money", "Money on the table", "When someone else records a spend or cashes in."),
    Category.new("dates", "Bills", "A bill that is due and still unpaid.")
  ].index_by(&:key).freeze

  # Activity pushes a person gets in a day before the rest stay in the inbox.
  DAILY_CAP = 8

  class << self
    def kinds
      @kinds ||= [ Kinds::SpendRecorded, Kinds::CashIn, Kinds::LoanRequested, Kinds::LoanAnswered,
                   Kinds::ReceiptRead, Kinds::BillDue ].index_by(&:key).freeze
    end

    def kind(key) = kinds[key.to_s]

    # After a commit: tell the people this concerns. Never raises into the
    # caller, since a notification must not undo the thing it reports.
    def publish(kind, subject:, household:, actor: nil)
      klass = self.kind(kind) or raise ArgumentError, "unknown notification kind #{kind.inspect}"
      return if household.nil? || household.demo?

      FanOutJob.perform_later(klass.key, subject, household.id, actor&.id)
    rescue StandardError => e
      Rails.error.report(e, handled: true, context: { notification: kind.to_s })
      nil
    end

    # A ledger entry that just committed (Ledger::Base). Undos and the kinds
    # nobody is told about yet publish nothing.
    def ledger(entry, actor:)
      return if entry.reversal?

      case entry.kind
      when "spend" then publish(:spend_recorded, subject: entry, household: entry.household, actor: actor)
      when "cash_in" then publish(:cash_in, subject: entry, household: entry.household, actor: actor)
      end
    end

    # Whether the ledger's own "Tari added a spend" toast is replaced by the
    # notification's (so a person sees one, not two).
    def covers?(entry) = !entry.reversal? && %w[spend cash_in].include?(entry.kind)

    # Unread lines that still stand, for the bell.
    def unread_count(user)
      user.notifications.unread.newest_first.limit(50).includes(:subject, :actor, :household).count(&:visible?)
    end
  end
end
