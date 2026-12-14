class TablesController < ApplicationController
  include MemberFilter

  # The root URL is the household table for members and the landing page for everyone else.
  allow_unauthenticated_access only: :show
  before_action :render_landing, only: :show

  def show
    @snapshot = Ledger::Snapshot.new(Current.household)
    # Bills are plans until paid: materialise this month's (and this week's)
    # due dates so the strip and each envelope's promised amount are real rows.
    Bills::Occurrences.ensure_for(Current.household,
      from: [ @snapshot.range.begin.to_date, Current.household.today ].min,
      to: [ @snapshot.range.end.to_date, Current.household.today + 7 ].max)
    @insight = Current.household.insights.visible.first
    @ai_notice_names = AiNotice.names_for(Current.membership)
    @loan_requests = LoanNotice.loans_for(Current.membership).to_a
    # M14: in-app mukando notices are the signed-in person's own (never broadcast).
    @mukando_waiting = Mukando::Notices.waiting_for(Current.user).to_a
    @mukando_flagged = Mukando::Notices.flagged_for(Current.user).to_a
    @memberships = Current.user.memberships.includes(:household).to_a
    # The member filter (All / Mine / a member): a view of shared envelopes by
    # keeper, never a privacy line. Nil in a household of one.
    @member_id = @snapshot.members.size > 1 ? member_filter_user_id : nil
    load_tour
  end

  private
    # The tour lives on real tables only (not the sample household).
    def load_tour
      return if Current.household.demo? || Current.household.pocket?
      @tour = Tour.new(Current.user)
      @tour_just_finished = @tour.card? && @tour.finish!
      Gamification::EvaluateJob.perform_later(Current.household.id) if @tour_just_finished
    end

    def public_page? = !authenticated?

    def render_landing
      render "landing/show", layout: "landing" unless authenticated?
    end
end
