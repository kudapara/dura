# The member filter on the Bills page and the table (All / Mine / a member).
# ?member=all|mine|<user id> picks it and it is remembered on the signed-in
# person's membership (Membership#member_filter), so both pages open on the
# last choice. Only this household's members can be picked; any other value
# reads as everyone. A view filter only: it never changes what anyone may see.
module MemberFilter
  extend ActiveSupport::Concern

  private
    def member_filter_user_id
      return @member_filter_user_id if defined?(@member_filter_user_id)
      remember_member_filter(params[:member].to_s) if params.key?(:member)
      @member_filter_user_id = Current.membership.member_filter_user_id
    end

    def remember_member_filter(value)
      value = "mine" if value == Current.user.id.to_s
      value = "all" unless value.match?(/\A(all|mine|\d+)\z/)
      value = "all" if value.match?(/\A\d+\z/) && !Current.household.memberships.exists?(user_id: value.to_i)
      Current.membership.update_column(:member_filter, value) unless Current.membership.member_filter == value
    end
end
