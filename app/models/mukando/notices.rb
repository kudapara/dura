module Mukando
  # In-app notices only (M14: no email except the invite). What a person
  # sees on her table, on Mukando and on each group's home:
  #
  #   waiting_for(user): confirmations still asking her (R22), in groups she
  #                      is still an active member of, on entries that stand
  #   flagged_for(user): disputed entries in groups she keeps (R24), for her
  #                      to reverse and record again
  #
  # Both go away by acting on them; nothing is stored to dismiss them.
  module Notices
    module_function

    def waiting_for(user)
      return Confirmation.none unless user
      Confirmation.pending.joins(:entry, :member)
        .merge(Member.active).where(mukando_members: { user_id: user.id })
        .where(mukando_entries: { status: %w[pending disputed] })
        .includes(entry: [ :group, :member, :from_location, :to_location, :recorded_by_member, :loan ])
        .order("mukando_entries.occurred_on, mukando_entries.id")
    end

    def flagged_for(user)
      return Entry.none unless user
      keeping = Group.joins(:keeper).merge(Member.active).where(mukando_members: { user_id: user.id }).select(:id)
      Entry.where(status: "disputed", group_id: keeping).includes(:group, :member, confirmations: :member).order(:id)
    end

    def count_for(user) = waiting_for(user).count + flagged_for(user).count
  end
end
