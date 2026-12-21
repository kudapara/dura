module Ledger
  # Single entry point for every cash movement (PRD §5.3). Each service:
  #   * resolves every referenced id through the household (tenancy),
  #   * writes entry + postings + detail in one transaction,
  #   * locks affected envelopes in id order and updates the balance cache,
  #   * after the outermost commit: logs, broadcasts Turbo Streams and enqueues
  #     Gamification::EvaluateJob.
  class Base
    attr_reader :household, :user

    def self.call(...) = new(...).call

    def initialize(household:, user:)
      @household = household
      @user = user
    end

    def call
      result = ApplicationRecord.transaction { perform }
      after_commit(result) if result.is_a?(Entry) && broadcast?
      result
    end

    private
      def perform = raise(NotImplementedError)

      # Nested services (e.g. ReviseSpend) suppress their own side effects and
      # let the outer service fire once.
      def broadcast? = !@silent

      def silently
        @silent = true
        self
      end

      def after_commit(entry)
        ActiveRecord.after_all_transactions_commit do
          log(entry)
          Ledger::Broadcaster.new(household, entry: entry, actor: user).broadcast
          Gamification::EvaluateJob.perform_later(household.id)
          Notifications.ledger(entry, actor: user) unless is_a?(Ledger::ReviseSpend)
        end
      end

      # Who touched which accounts, never how much or why (security F-1):
      # amounts and notes stay in the database, reachable through entry_id.
      def log(entry)
        Rails.logger.info({
          event: "ledger.#{entry.kind}", household_id: household.id, entry_id: entry.id,
          kind: entry.kind, reversal_of: entry.reversed_entry_id, user_id: user.id,
          accounts: entry.postings.map { |p| "#{p.account_type}:#{p.account_id}" }
        }.to_json)
      end

      def envelope!(id, allow_piggy: true, allow_archived: false)
        raise Ledger::Error, "Pick an envelope." if id.blank?
        envelope = household.envelopes.find(id)
        raise Ledger::Error, "#{envelope.name} is archived." if envelope.archived? && !allow_archived
        raise Ledger::Error, "Use the piggy bank screen for savings." if envelope.piggy? && !allow_piggy
        envelope
      end

      # Notes of one currency never become another's except by an exchange
      # (D3). The message names both and points at the way through.
      def same_currency!(a, b)
        return if a.currency_code == b.currency_code
        raise Ledger::Error, "#{a.name} holds #{a.currency.name} and #{b.name} holds #{b.currency.name}. " \
          "Change the money first (Change money), then try again."
      end

      def positive_amount!(cents, label = "Amount")
        raise Ledger::Error, "#{label} must be more than zero." unless cents.is_a?(Integer) && cents.positive?
        cents
      end

      def new_entry(kind, note: nil, occurred_at: nil, reversed_entry: nil)
        household.entries.new(kind: kind, note: note.presence&.strip, created_by: user,
          occurred_at: occurred_at || Time.current, reversed_entry: reversed_entry)
      end

      # Every posting names its currency (R2): an envelope's own, or for an
      # external account the currency of the envelope leg it balances.
      def add_posting(entry, account_type, account_id, cents, currency:)
        return if cents.zero?
        entry.postings.build(household: household, account_type: account_type, account_id: account_id.to_s,
          amount_cents: cents, currency_code: currency)
      end

      # Saves the entry (model validates zero-sum; the deferred DB trigger
      # re-checks at commit) and applies envelope deltas to the cached balance
      # with the affected rows locked in id order to avoid deadlocks.
      def save_and_apply!(entry)
        deltas = Hash.new(0)
        entry.postings.each { |p| deltas[p.account_id.to_i] += p.amount_cents if p.account_type == "Envelope" }
        locked = household.envelopes.where(id: deltas.keys).order(:id).lock.to_a
        raise ActiveRecord::RecordNotFound, "envelope outside household" if locked.size != deltas.keys.uniq.size

        entry.save!
        locked.each do |envelope|
          delta = deltas[envelope.id]
          next if delta.zero?
          envelope.update_columns(balance_cents: envelope.balance_cents + delta, updated_at: Time.current)
        end
        entry
      end
  end
end
