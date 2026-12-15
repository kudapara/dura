module Consents
  # Records a "yes" (Legal 5.3): one new consent row per kind, the Terms
  # acceptance on the user for the core consent, and the copy of the text,
  # emailed at once (or, for Visa users with no real address, marked as shown
  # on screen with a download link). Kinds already active are left alone, so a
  # double submit doesn't write twice or send two emails.
  #
  #   Consents::Grant.call(user:, kinds: %w[core ai], ip:, user_agent:)
  #
  # AI can't be granted without core: it only counts on top of it.
  class Grant
    def self.call(...) = new(...).call

    def initialize(user:, kinds:, ip: nil, user_agent: nil, now: Time.current)
      @user, @ip, @user_agent, @now = user, ip, user_agent.to_s.first(500).presence, now
      @kinds = Array(kinds).map(&:to_s).uniq
      raise ArgumentError, "unknown consent kind: #{(@kinds - Consent::KINDS).join(", ")}" if (@kinds - Consent::KINDS).any?
    end

    # Returns the rows written (empty when everything was already granted).
    def call
      rows = User.transaction do
        @user.lock!
        kinds = @kinds.reject { |kind| Consent.active?(@user, kind) }
        if kinds.include?("ai") && !kinds.include?("core") && !Consent.active?(@user, :core)
          raise ArgumentError, "AI consent needs the core consent first"
        end

        kinds.sort_by { |kind| Consent::KINDS.index(kind) }.map do |kind|
          # The core checkbox names the current Privacy Notice, so whoever
          # ticks it has nothing new to be told about it (PrivacyNotice).
          if kind == "core"
            @user.update_columns(terms_version: Consent::TERMS_VERSION, terms_accepted_at: @now,
              privacy_notice_seen_version: Consent::PRIVACY_VERSION)
          end
          @user.consents.create!(kind: kind, version: Consent::VERSION, granted_at: @now,
            ip_address: @ip, user_agent: @user_agent, copy_via: copy_via)
        end
      end
      return rows if rows.empty?

      Rails.logger.info({ event: "consent.granted", user_id: @user.id, kinds: rows.map(&:kind), version: Consent::VERSION }.to_json)
      ConsentsMailer.copy(@user, rows.map(&:kind), @now).deliver_later if copy_via == "email"
      rows
    end

    private
      def copy_via = @user.reachable_by_email? ? "email" : "screen"
  end
end
