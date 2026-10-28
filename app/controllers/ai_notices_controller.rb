# Dismisses the "<name> turned on AI" notice on the table (Legal 5.6 Q-6).
class AiNoticesController < ApplicationController
  def destroy
    AiNotice.dismiss!(Current.membership)
    respond_to do |format|
      format.turbo_stream { render turbo_stream: turbo_stream.remove("ai-notice") }
      format.html { redirect_to root_path, status: :see_other }
    end
  end
end
