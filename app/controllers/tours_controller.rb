# The new-member tour: the welcome spotlight (seen), the "Learn the table"
# checklist card (show; reloaded as the ledger changes), and the sticker at
# the end. Progress itself is derived from real activity (Tour).
class ToursController < ApplicationController
  def show
    tour = Tour.new(Current.user)
    just_finished = !Current.household.demo? && tour.card? && tour.finish!
    Gamification::EvaluateJob.perform_later(Current.household.id) if just_finished
    render partial: "tours/card", locals: { tour: tour, household: Current.household, just_finished: just_finished }
  end

  # Welcome spotlight finished or skipped.
  def seen
    Current.user.update!(tour_seen_at: Time.current) if Current.user.tour_seen_at.nil?
    head :no_content
  end

  # Hide the checklist, or stick the earned sticker on the table.
  def dismiss
    Current.user.update!(tour_dismissed_at: Time.current)
    redirect_to root_path, status: :see_other
  end

  def restart
    Tour.new(Current.user).restart!
    redirect_to root_path, status: :see_other
  end
end
