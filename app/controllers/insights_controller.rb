class InsightsController < ApplicationController
  def dismiss
    insight = Current.household.insights.find(params[:id])
    insight.update!(dismissed_at: Time.current)
    respond_to do |format|
      format.turbo_stream { render turbo_stream: turbo_stream.remove(insight) }
      format.html { redirect_to root_path }
    end
  end
end
