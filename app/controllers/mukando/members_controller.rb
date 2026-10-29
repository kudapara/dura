# The members list (R19, M11): first names only. The keeper also sees the
# email addresses of invites still waiting (and only those), with Cancel.
module Mukando
  class MembersController < BaseController
    before_action :set_group

    def index
      @members = group.active_members.includes(:user).to_a
      @keeper = group.keeper_member_id == me.id
      @invites = @keeper ? group.invites.live.order(:created_at).to_a : []
      @cycle = group.open_cycle
    end
  end
end
