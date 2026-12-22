module Notifications
  # A kind that belongs to a savings group. A group has no household: who is
  # told comes from the group's own active members, and each member's level
  # and mute for that group decide what reaches their phone.
  #
  # Legal's conditions (kanban t_683f0b2d): only active members; a push shows
  # the group's name and a fixed line, never an amount, a balance, another
  # member's name or anything typed; and nothing here sends email (M14).
  class GroupKind < Kind
    self.scope = :group
    self.wait = 20.seconds
    self.ttl = 1.day

    # The users behind these members, active ones only.
    def self.users_of(*members)
      members.flatten.compact.select(&:active?).filter_map(&:user)
    end

    def icon = "handshake"
    def membership = group&.member_for(user)
    def entitled? = membership.present?
    def place = group&.name
    def zone = group&.zone || Time.zone
    def household = nil
    # Amounts never show, whatever the person's lock screen switch says.
    def detail = nil
    def push_body(amounts:) = "In #{group.name}. Open Dura to see it."
    def path = routes.mukando_group_path(group)
  end
end
