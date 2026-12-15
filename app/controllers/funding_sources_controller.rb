class FundingSourcesController < ApplicationController
  def index
    @sources = Current.household.funding_sources.order(:archived_at, :id)
  end

  def create
    source = Current.household.funding_sources.new(name: params.dig(:funding_source, :name))
    if source.save
      redirect_to funding_sources_path, notice: "#{source.name} added."
    else
      redirect_to funding_sources_path, alert: "Give it a name."
    end
  end

  def update
    source = Current.household.funding_sources.find(params[:id])
    if params[:restore]
      source.update!(archived_at: nil)
      notice = "#{source.name} is back."
    elsif (name = params.dig(:funding_source, :name).to_s.strip).present?
      was = source.name
      source.update!(name: name)
      notice = was == name ? nil : "Renamed to #{name}."
    end
    redirect_to funding_sources_path, notice: notice, status: :see_other
  end

  def destroy
    source = Current.household.funding_sources.find(params[:id])
    source.update!(archived_at: Time.current)
    redirect_to funding_sources_path, notice: "#{source.name} archived. Past cash-ins keep it.", status: :see_other
  end
end
