# Me in this group (R53, M12, C-5, C-6): my records as CSV any time, a copy
# of the agreement I gave, and leaving (once the cycle I am in has closed,
# or before the first). Withdrawing consent mid-cycle is possible at any time
# by writing to privacy@ or by closing the account; the page says so.
module Mukando
  class MembershipsController < BaseController
    before_action :set_group

    def show
      @keeper = group.keeper_member_id == me.id
      @cycle = group.open_cycle
      @in_cycle = @cycle&.participant?(me)
      @alone = group.active_members.where.not(id: me.id).none?
    end

    def export
      csv = Export.new(me).to_csv
      send_data csv, type: "text/csv", disposition: "attachment",
        filename: "dura-mukando-#{group.name.parameterize.presence || "group"}-#{group.today.iso8601}.csv"
    end

    def agreement
      @copy = me.consent_copy
    end

    def destroy
      name = group.name
      left = Leave.call(group: group, user: Current.user)
      notice = left ? "You've left #{name}. The others see you as a former member from now on." : "You've closed #{name}. Its book is deleted."
      redirect_to mukando_root_path, status: :see_other, notice: notice
    end
  end
end
