class ExportsController < ApplicationController
  # Someone who says no to the core consent can still take their records
  # (Legal 5.4, K-4: "anyone who says no can export and leave").
  skip_consent_check

  def show
    exporter = Households::Export.new(Current.household)
    stamp = Current.household.today.iso8601
    respond_to do |format|
      format.csv { send_data exporter.to_csv, filename: "kitchen-table-#{stamp}.csv", type: "text/csv" }
      format.json { send_data exporter.to_json, filename: "kitchen-table-#{stamp}.json", type: "application/json" }
    end
  end
end
