module Mukando
  # M9 / R19 / R49 / D-3: accepting an invite. Works for a brand-new Dura
  # user with no household. She needs Dura's core consent and her own
  # explicit tick of the group consent, recorded with its version. Accepting
  # deletes the invite (it held only her email; C-4). The consent is stored
  # with its version, time and IP address (C-5). A cycle already running
  # goes on without her; she is in the next one.
  class Join
    def self.call(...) = new(...).call

    def initialize(token:, user:, group_consent:, ip: nil)
      @token, @user, @group_consent, @ip = token, user, group_consent, ip
    end

    def call
      raise Error, "Agree to Dura's terms and privacy notice first." unless @user.core_consent?
      raise Error, "Tick the box to agree to what members of the group will see." unless ActiveModel::Type::Boolean.new.cast(@group_consent)

      ApplicationRecord.transaction do
        invite = Mukando::Invite.lock.find_live!(@token)
        group = invite.group
        group.lock!
        raise Error, "You're already in #{group.name}." if group.member_for(@user)
        raise Error, "#{group.name} already has #{Group::MAX_MEMBERS} members." if group.full?
        now = Time.current
        member = group.members.create!(user: @user, position: group.members.maximum(:position).to_i + 1,
          consent_version: GROUP_CONSENT_VERSION, consented_at: now, consent_ip: @ip, joined_at: now,
          notifications_level: "all") # the text just agreed to covers date reminders
        invite.destroy!
        member
      end
    rescue ActiveRecord::RecordNotFound
      raise Error, "This invite has expired or was already used. Ask the keeper for a new one."
    end
  end
end
