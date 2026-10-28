# N8: a pending loan request shows on the table of every member who can
# approve it (anyone but the requester), the same in-app pattern as AiNotice.
# Dismissing hides the requests made so far; a newer request shows again.
# Acting on a request (approve, decline) takes it off the table anyway, since
# only pending loans are listed. No email in v1.
module LoanNotice
  module_function

  def loans_for(membership)
    household = membership.household
    return Loan.none unless household.loans?

    scope = household.loans.pending.where.not(requested_by_id: membership.user_id)
    scope = scope.where("loans.created_at > ?", membership.loan_notice_seen_at) if membership.loan_notice_seen_at
    scope.includes(:requested_by, :household).order(:created_at, :id)
  end

  def dismiss!(membership, now: Time.current)
    membership.update!(loan_notice_seen_at: now)
  end
end
