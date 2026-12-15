# Preview at /rails/mailers. Built from the dev database; nothing is saved.
class DigestsMailerPreview < ActionMailer::Preview
  def weekly
    household = Household.real.shared.where.associated(:entries).distinct.first || Household.shared.first || Household.first
    user = household.users.order(:id).first
    DigestsMailer.weekly(user, household, household.today.beginning_of_week(:monday))
  end
end
