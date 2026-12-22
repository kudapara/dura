module Mukando
  # R18 / M13 / T-4: a person starts a group and becomes its keeper and first
  # member. She must tick the closed-circle box (stored with its time and
  # version) and give the same group consent every member gives (M9).
  # No household is needed or touched (M1, M9).
  class CreateGroup
    def self.call(...) = new(...).call

    def initialize(user:, name:, contribution_day:, closed_circle:, group_consent:, currency_code: "USD",
                   currency_symbol: "$", time_zone: "Africa/Harare", ip: nil)
      @ip = ip
      @user, @name, @contribution_day = user, name, contribution_day
      @closed_circle, @group_consent = closed_circle, group_consent
      @currency_code, @currency_symbol, @time_zone = currency_code, currency_symbol, time_zone
    end

    def call
      raise Error, "Agree to Dura's terms and privacy notice first." unless @user.core_consent?
      raise Error, "Tick the box to confirm the group is only for people you invite." unless ActiveModel::Type::Boolean.new.cast(@closed_circle)
      raise Error, "Tick the box to agree to what members of the group will see." unless ActiveModel::Type::Boolean.new.cast(@group_consent)

      now = Time.current
      ApplicationRecord.transaction do
        group = Group.new(name: @name, contribution_day: @contribution_day.to_i, currency_code: @currency_code,
          currency_symbol: @currency_symbol, time_zone: @time_zone,
          closed_circle_confirmed_at: now, closed_circle_version: Consent::TERMS_VERSION) # T-4: with the Terms version
        raise Error, group.errors.full_messages.to_sentence unless group.save
        keeper = group.members.create!(user: @user, position: 1, consent_version: GROUP_START_CONSENT_VERSION,
          consented_at: now, consent_ip: @ip, joined_at: now, notifications_level: "all")
        group.update!(keeper: keeper)
        group
      end
    end
  end
end
