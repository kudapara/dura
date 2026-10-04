class ExportsController < ApplicationController
  def show
    exporter = Households::Export.new(Current.household)
    stamp = Current.household.today.iso8601
    respond_to do |format|
      format.csv { send_data exporter.to_csv, filename: "kitchen-table-#{stamp}.csv", type: "text/csv" }
      format.json { send_data exporter.to_json, filename: "kitchen-table-#{stamp}.json", type: "application/json" }
    end
  end
end
