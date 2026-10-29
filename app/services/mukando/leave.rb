module Mukando
  # R53 / M12 / D-6: a member leaves. Only before her first cycle or once the
  # cycle she is in has closed, with nothing waiting on her and nothing held
  # by her for the group. Her row is pseudonymised at once ("Former member
  # 3"): her entries stay for the others, without her name. The keeper hands
  # the role over first (OfferKeeper); a keeper alone in the group closes it
  # by leaving (the group and its book are deleted).
  class Leave < Base
    attr_reader :group, :user

    def initialize(group:, user:)
      @group, @user = group, user
    end

    private
      def perform
        me = actor
        others = group.active_members.where.not(id: me.id)
        if others.none?
          group.destroy_book!
          return nil
        end
        raise Error, "Hand the keeper role to another member first." if me.keeper?
        cycle = group.open_cycle
        raise Error, "You can leave once this cycle has closed." if cycle&.participant?(me)
        if Confirmation.joins(:entry).where(member: me, state: "pending", mukando_entries: { status: %w[pending disputed] }).exists?
          raise Error, "Confirm or dispute what's waiting for you first."
        end
        book = group.book
        held = group.locations.where(holder_member: me).select { book.balance_cents(it).nonzero? || book.waiting_change_cents(it).nonzero? }
        raise Error, "Hand over what you hold for the group first (#{held.map(&:label).to_sentence})." if held.any?

        group.locations.where(holder_member: me, archived_at: nil).update_all(archived_at: Time.current)
        group.update!(keeper_offer: nil, keeper_offered_at: nil) if group.keeper_offer_member_id == me.id
        group.invites.where(invited_by_member: me).delete_all
        me.pseudonymise!
        me
      end
  end
end
