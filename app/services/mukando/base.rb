module Mukando
  # Shared plumbing for the services that change a group's book. Each one
  # locks the group row for its whole transaction (so two keepers' taps can't
  # both spend the same pool money) and raises Mukando::Error with the words
  # people see when it refuses.
  class Base
    def self.call(...) = new(...).call

    def call
      ApplicationRecord.transaction do
        group.lock!
        perform
      end
    end

    private
      def perform = raise(NotImplementedError)

      # Tell the people a change concerns, once it has committed
      # (Notifications). The acting person is never told about her own act.
      def tell(kind, subject, **params)
        by = user
        ActiveRecord.after_all_transactions_commit { Notifications.publish(kind, subject: subject, actor: by, params: params) }
      end

      def fmt(cents) = group.format_money(cents)
      def today = group.today

      # The acting person's own membership (active only).
      def actor
        @actor ||= group.member_for(user) or raise Error, "Only members of #{group.name} can do that."
      end

      # K2 / R21: the keeper records; members confirm.
      def keeper!
        actor
        raise Error, "Only the keeper of #{group.name} can do that." unless group.keeper_member_id == actor.id
        actor
      end

      def open_cycle!
        group.open_cycle or raise Error, "#{group.name} has no cycle running."
      end

      # R50 / D-3 / L-6: only a member who joined (and hasn't left) can be
      # named. settling: true also allows a member who withdrew her consent
      # (C-6), for the entries that settle her current cycle only.
      def active_member!(id, settling: false)
        member = group.members.find_by(id: id)
        raise Error, "That person isn't a member of #{group.name}." unless member
        return member if member.active?
        if member.withdrawn? && member.left_at.nil?
          return member if settling
          raise Error, "#{member.display_name} has withdrawn from the group. Only entries that settle this cycle can name her."
        end
        raise Error, "That person isn't a member of #{group.name}."
      end

      def participant!(cycle, id, settling: false)
        member = active_member!(id, settling: settling)
        raise Error, "#{member.display_name} isn't part of this cycle." unless cycle.participant?(member)
        member
      end

      def location!(id)
        location = group.locations.usable.find_by(id: id) or raise Error, "Pick where the money is."
        location
      end

      def amount!(cents)
        cents = Money.parse(cents.to_s) unless cents.is_a?(Integer)
        raise Error, "Enter an amount above zero." unless cents.is_a?(Integer) && cents.positive?
        cents
      end

      def covers!(location, cents)
        available = group.book.available_cents(location)
        return if cents <= available
        raise Error, "#{location.label} holds #{fmt([ available, 0 ].max)} that can leave it."
      end

      def date!(value)
        return today if value.blank?
        value.is_a?(Date) ? value : Date.iso8601(value.to_s)
      rescue Date::Error
        raise Error, "Pick a date."
      end

      # M4: one confirmation per involved member; the recorder's own is
      # confirmed at once, so an entry only she is involved in is confirmed.
      def record!(involved:, **attrs)
        entry = group.entries.create!({ occurred_on: today }.merge(attrs, recorded_by_member: actor))
        # C-6: a member who withdrew is no longer asked to confirm anything.
        involved.compact.uniq(&:id).select(&:active?).each do |member|
          mine = member.id == actor.id
          confirmation = entry.confirmations.create!(member: member, state: mine ? "confirmed" : "pending", decided_at: (Time.current if mine))
          tell(:mukando_confirm, confirmation) unless mine
        end
        entry.refresh_status!
        entry
      end
  end
end
