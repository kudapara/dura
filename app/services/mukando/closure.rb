module Mukando
  # Account closure and mukando (M12, D-6; called from Users::Closure).
  #
  #   request!: a keeper of a group with other members hands the role over
  #             first (Users::Closure raises KeeperMustHandOver).
  #   close!:   in every group she is still in:
  #             * alone (no other active member): the group and its book go;
  #             * keeper (a request that came another way): the role passes to
  #               the longest-standing other member, so a closure is never
  #               stuck past 30 days;
  #             * her member row is pseudonymised ("Former member 3"): her
  #               entries stay for the others' claims and the share-out;
  #             * invites she sent are deleted.
  #             Invites addressed to her email are deleted too.
  #
  # Mukando rows point at members, never at users. The only user FK is
  # mukando_members.user_id, which pseudonymisation clears (and which is ON
  # DELETE SET NULL, guarded by a CHECK that the row was pseudonymised), so
  # none belongs in Users::Closure::REFERENCES.
  class Closure
    def self.keeper_blockers(user)
      Group.joins(:keeper).where(mukando_members: { user_id: user.id }).order(:id).select do |group|
        group.active_members.where.not(user_id: user.id).exists?
      end
    end

    def self.close!(user, now: Time.current) = new(user, now:).close!

    def initialize(user, now: Time.current)
      @user, @now = user, now
    end

    # Returns counts only (it is logged).
    def close!
      deleted = pseudonymised = 0
      Member.active.where(user_id: @user.id).includes(:group).find_each do |member|
        group = member.group
        group.lock!
        others = group.active_members.where.not(id: member.id).order(:joined_at, :id)
        if others.none?
          group.destroy_book!
          deleted += 1
          next
        end
        group.update!(keeper: others.first) if group.keeper_member_id == member.id
        group.update!(keeper_offer: nil, keeper_offered_at: nil) if group.keeper_offer_member_id == member.id
        group.invites.where(invited_by_member: member).delete_all
        member.pseudonymise!(now: @now)
        pseudonymised += 1
      end
      Invite.where(email: @user.email_address).delete_all
      { mukando_groups_deleted: deleted, mukando_members_pseudonymised: pseudonymised }
    end
  end
end
