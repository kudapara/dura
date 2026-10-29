# Where the money is kept (K3, R28, R30, C-8): every place, who holds it, its
# confirmed balance with waiting and disputed money apart, and the pool total
# they add up to. The keeper adds places from the Record sheet and puts away
# an empty one (never deleted: past entries still name it).
module Mukando
  class LocationsController < BaseController
    before_action :set_group
    before_action :require_keeper!, only: :archive

    def index
      @book = group.book
      @keeper = group.keeper_member_id == me.id
      @rows = @book.by_location(include_archived: true)
    end

    def archive
      location = ArchiveLocation.call(group: group, user: Current.user, location_id: params[:id])
      redirect_to mukando_group_locations_path(group), notice: "Put away #{location.label}. Past entries still show it.", status: :see_other
    end
  end
end
