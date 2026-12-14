# Settings: a grouped list of rows, each opening its own page. On a phone the
# list and a page are separate screens; from 960 px they sit side by side
# (settings/show renders both, CSS decides which shows). Account is the same
# frame rendered by AccountsController at /account.
class SettingsController < ApplicationController
  SECTIONS = %w[appearance household notifications calendar privacy install help danger].freeze

  def show
    @section = params[:section].presence_in(SECTIONS)
    load_section(@section || "appearance")
  end

  private
    def load_section(section)
      case section
      when "household"
        @envelopes = Current.household.envelopes.spendable.ordered
        @archived = Current.household.envelopes.where.not(archived_at: nil).ordered
      when "calendar"
        current_membership.ensure_calendar_feed_token!
      end
    end
end
