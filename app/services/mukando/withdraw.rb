module Mukando
  # C-6 (rulings 3.4): a member withdraws her group consent, at any time,
  # free, without giving a reason (CDPA s11(2)). Self-serve through account
  # closure or withdrawing core consent (Users::Closure.request! calls this
  # for every group she is in); group-only on a request to privacy@, from a
  # console:
  #
  #   bin/rails mukando:withdraw MEMBER_ID=12
  #
  # From then on she is asked to confirm nothing, takes no part in a later
  # cycle, and the keeper can record about her only what settles the current
  # cycle: repayments, the payout due to her, missed (already due)
  # contributions, her share-out, and moving group money she holds to
  # another member. Once that cycle closes she is pseudonymised (C-7); with
  # no cycle running, at once. A keeper's role passes to the
  # longest-standing other member (withdrawal can't wait for a handover).
  class Withdraw
    def self.call(...) = new(...).call

    def initialize(member:, now: Time.current)
      @member, @now = member, now
    end

    def call
      group = @member.group
      ApplicationRecord.transaction do
        group.lock!
        @member.reload
        return @member if @member.withdrawn? || @member.pseudonymised?
        others = group.active_members.where.not(id: @member.id).order(:joined_at, :id)
        if group.keeper_member_id == @member.id && others.any?
          group.update!(keeper: others.first)
        end
        group.update!(keeper_offer: nil, keeper_offered_at: nil) if group.keeper_offer_member_id == @member.id
        group.invites.where(invited_by_member: @member).delete_all
        @member.update!(withdrawn_at: @now)
        @member.pseudonymise!(now: @now) unless group.open_cycle&.participant?(@member)
        Rails.logger.info({ event: "mukando.member.withdrawn", group_id: group.id, member_id: @member.id }.to_json)
        @member
      end
    end
  end
end
