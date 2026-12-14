# Per-person labels: a member's avatar (initial on a colour) and the member
# filter chips (All / Mine / each member). Colours follow the member's place
# in the household (oldest account first), so a member is the same colour on
# the bar, the chips, the bill rows and the envelopes. The colours are the
# identification hues in tokens.css (--env-*), so they hold in light and dark.
module MembersHelper
  MEMBER_COLORS = %w[clay teal amber plum blue olive].freeze

  # A CSS colour value: var(--env-<key>).
  def member_color(user, members)
    "var(--env-#{MEMBER_COLORS[(members.index { it.id == user.id } || user.id) % MEMBER_COLORS.size]})"
  end

  def member_avatar(user, members, css: nil)
    tag.span(user.display_name.first.upcase, class: [ "avatar", "member", css ], title: user.display_name,
      style: "--m:#{member_color(user, members)}", aria: { hidden: true })
  end

  # Chips that link to ?member=; the current one is marked. Hidden for a
  # household of one (a pocket): there is nobody to filter by.
  def member_chips(members, url_for_member:, label:)
    return if members.size < 2
    selected = Current.membership&.member_filter_user_id
    chips = [ [ "All", "all", selected.nil?, nil ], [ "Mine", "mine", selected == Current.user.id, nil ] ]
    members.reject { it.id == Current.user.id }.each { |m| chips << [ m.display_name, m.id, selected == m.id, m ] }
    tag.nav(class: "member-chips chips", aria: { label: label }) do
      safe_join(chips.map do |name, value, on, member|
        link_to url_for_member.call(value), class: [ "chip", ("on" if on) ], aria: { current: on ? "true" : nil },
          data: { member: value } do
          safe_join([ (member_avatar(member, members) if member), name ].compact)
        end
      end)
    end
  end
end
