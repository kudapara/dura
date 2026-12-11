module Consents
  # Records a "no more" (Legal 5.4). Free, no reason asked (CDPA s11(2)).
  #
  #   ai    one new withdrawal row. AiGate reads consent rows on every call,
  #         so the coach, the check-in and receipt reading stop from the next
  #         request (background AI carries on only in households where another
  #         current member still has AI on, K-5).
  #   core  withdraws AI too (it only counts on top of core), then disables
  #         the account (disabled_at: no web or API sign-in from now), marks it
  #         for closure (closure_requested_at, picked up by the E-6 closure flow
  #         within 30 days), unlinks Muchiround Visa (so that Visa can link to
  #         another Dura account at once) and signs out every device and API
  #         token. The export
  #         is offered BEFORE this runs (the screen in slice 2): afterwards the
  #         person can't sign in. Shared-household records they made stay with
  #         those households, as the text says.
  #
  # Every withdrawal is a consent row (the audit trail) and a log line.
  class Withdraw
    def self.call(...) = new(...).call

    def initialize(user:, kind:, ip: nil, user_agent: nil, now: Time.current)
      @user, @kind, @ip, @user_agent, @now = user, kind.to_s, ip, user_agent.to_s.first(500).presence, now
      raise ArgumentError, "unknown consent kind: #{@kind}" unless Consent::KINDS.include?(@kind)
    end

    # Returns the rows written.
    def call
      rows = User.transaction do
        @user.lock!
        kinds = @kind == "core" ? %w[ai core] : %w[ai]
        written = kinds.filter_map { |kind| withdraw(kind) }
        if @kind == "core"
          close_account!
          release_credentials!
        end
        written
      end

      rows.each do |row|
        Rails.logger.info({ event: "consent.withdrawn", user_id: @user.id, kind: row.kind, version: row.version }.to_json)
      end
      Rails.logger.info({ event: "account.disabled", user_id: @user.id, reason: "consent_withdrawn" }.to_json) if @kind == "core"
      rows
    end

    private
      # A withdrawal row only when the latest answer is a yes (any version):
      # withdrawing twice changes nothing. It records the text in force now
      # (Legal 4.13 C: new grants and withdrawals record the current VERSION);
      # the grant it ends is the row before it.
      def withdraw(kind)
        latest = Consent.latest_for(@user, kind)
        return unless latest&.grant?
        @user.consents.create!(kind: kind, version: Consent::VERSION, withdrawn_at: @now,
          ip_address: @ip, user_agent: @user_agent)
      end

      # The Visa link goes now, not with the user row 29 days later: the
      # unique visa_sub would otherwise keep that Visa from linking to another
      # Dura account until the closure job runs.
      def close_account!
        @user.update_columns(disabled_at: @user.disabled_at || @now,
          closure_requested_at: @user.closure_requested_at || @now,
          visa_sub: nil, visa_linked_at: nil, visa_link_notice_version: nil, updated_at: @now)
        @user.sessions.destroy_all
      end

      # A withdrawal (Legal D2 / Harvey 3.3) must also kill the credentials
      # that outlive sign-in: the household calendar links are bearer URLs and
      # the push subscriptions are device capabilities, so both go now
      # instead of when the closure job deletes the memberships 29 days later.
      def release_credentials!
        @user.memberships.find_each(&:revoke_calendar_feed!)
        @user.web_push_subscriptions.destroy_all
      end
  end
end
