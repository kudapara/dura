class HouseholdsController < ApplicationController
  include SettingsResponder
  skip_household only: %i[new create demo switch]
  before_action :set_owned_household, only: :destroy
  before_action :require_owner!, only: :update

  def new
    @household = Household.new
    @picked = Envelope::PRESETS.first(4).map(&:first)
  end

  def create
    household = Households::Setup.call(user: Current.user, **setup_params)
    switch_household!(household)
    redirect_to root_path(open: "cash_in")
  rescue ActiveRecord::RecordInvalid => e
    @household = Household.new(name: params[:name])
    @picked = Array(params[:envelopes])
    @error = e.record.errors.full_messages.to_sentence
    render :new, status: :unprocessable_entity
  end

  # "Explore with sample data": a separate demo household, never mixed with
  # real data, deletable in one tap.
  def demo
    household = Households::DemoBuilder.call(user: Current.user)
    switch_household!(household)
    redirect_to root_path
  end

  # Settings > Household > Details: each field saves on change.
  def update
    household = Current.household
    if household.update(params.expect(household: %i[name currency_symbol time_zone month_start_day]))
      respond_setting "household", "household-details", saved_message(household)
    else
      message = household.errors.full_messages.to_sentence
      household.restore_attributes
      respond_setting "household", "household-details", message, ok: false
    end
  end

  def switch
    membership = Current.user.memberships.find_by!(household_id: params[:id])
    switch_household!(membership.household)
    # "Close my account" sends an owner to Members to hand the household over.
    to_members = params[:to] == "members" && !membership.household.pocket?
    redirect_to(to_members ? memberships_path : root_path)
  end

  def destroy
    unless @household.demo? || params[:confirm_name].to_s.strip == @household.name
      return redirect_to settings_section_path("danger"), alert: "Type the household name exactly to delete it."
    end
    # Detach members now so nobody lands on it; the job hard-deletes data + blobs.
    # Bare association#delete_all would nullify household_id (no dependent:);
    # delete the rows explicitly.
    Membership.where(household_id: @household.id).delete_all
    Invitation.where(household_id: @household.id).delete_all
    Households::DestroyJob.perform_later(@household.id)
    session.delete(:household_id)
    redirect_to root_path, status: :see_other,
      notice: "#{@household.demo? ? "Sample household" : @household.pocket? ? "Private pocket" : @household.name} deleted."
  end

  private
    def saved_message(household)
      changes = household.saved_changes
      return "Saved. Months now start on the #{household.month_start_day.ordinalize}." if changes.key?("month_start_day")
      return "Saved. Amounts now show #{household.currency_symbol}." if changes.key?("currency_symbol")
      return "Saved. Times now follow #{helpers.zone_label(household)} time." if changes.key?("time_zone")
      return "Saved. This household is now #{household.name}." if changes.key?("name")
      "Saved."
    end

    def setup_params
      {
        name: params[:name], envelope_names: Array(params[:envelopes]),
        goal_name: params[:goal_name], goal_cents: Money.parse(params[:goal]) || 0,
        currency_symbol: params[:currency_symbol], time_zone: params[:time_zone]
      }
    end

    def set_owned_household
      membership = Current.user.memberships.find_by!(household_id: params[:id])
      return head(:forbidden) unless membership.owner?
      @household = membership.household
    end
end
