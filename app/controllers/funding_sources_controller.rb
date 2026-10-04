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
    else
      source.update!(name: params.dig(:funding_source, :name)) if params.dig(:funding_source, :name).present?
    end
    redirect_to funding_sources_path
  end

  def destroy
    Current.household.funding_sources.find(params[:id]).update!(archived_at: Time.current)
    redirect_to funding_sources_path, status: :see_other
  end
end
