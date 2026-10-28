class ExportsController < ApplicationController
  # Someone who says no to the core consent can still take their records
  # (Legal 5.4, K-4: "anyone who says no can export and leave").
  skip_consent_check

  # household_id: any household of the signed-in person (Settings > "Your
  # agreement" offers each one before withdrawal); default the current one.
  def show
    household = params[:household_id] ? Current.user.households.find(params[:household_id]) : Current.household
    exporter = Households::Export.new(household)
    stamp = household.today.iso8601
    respond_to do |format|
      format.csv { send_data exporter.to_csv, filename: "kitchen-table-#{stamp}.csv", type: "text/csv" }
      format.json { send_data exporter.to_json, filename: "kitchen-table-#{stamp}.json", type: "application/json" }
    end
  end
end
