# R24 / D-8: the keeper corrects a disputed (or wrong) entry by reversing it
# and recording the right one; nothing is edited in place.
module Mukando
  class EntriesController < BaseController
    before_action :set_group, :require_keeper!

    def reverse
      entry = group.entries.find(params[:id])
      Reverse.call(entry: entry, user: Current.user, note: params[:note])
      redirect_to mukando_group_path(group), status: :see_other,
        notice: "Reversed: #{entry.label}. Record the right entry from Record if something did happen."
    end
  end
end
