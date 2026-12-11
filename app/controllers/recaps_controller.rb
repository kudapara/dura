class RecapsController < ApplicationController
  # The month (or year) in review, and the JSON that feeds its share card.
  # Everything is loaded through Current.household, so a household's recap can
  # never see another household's book, and a pocket's only ever its own.
  def show
    @summary = summary
  end

  # The share card's data. Amounts and the household name are opt-in: by
  # default the card carries percentages, counts and envelope names only.
  def card
    render json: summary.card(amounts: params[:amounts] == "1", name: params[:name] == "1")
  end

  private
    def summary = Recaps::Summary.new(Current.household, kind: kind, at: at)

    def kind = params[:year].present? ? :year : :month

    # Bad values fall back to now, like the month summary page.
    def at
      zone = Current.household.zone
      if params[:year].to_s.match?(/\A\d{4}\z/)
        zone.local(params[:year].to_i, 6, 1)
      elsif params[:month].to_s.match?(/\A\d{4}-(0[1-9]|1[0-2])\z/)
        year, month = params[:month].split("-").map(&:to_i)
        zone.local(year, month, Current.household.month_start_day) + 1.hour
      else
        Time.current
      end
    end
end
