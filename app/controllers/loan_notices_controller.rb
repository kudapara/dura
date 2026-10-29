# Dismisses the "<name> asks to borrow from the piggy" notice on the table (N8).
class LoanNoticesController < ApplicationController
  def destroy
    LoanNotice.dismiss!(Current.membership)
    respond_to do |format|
      format.turbo_stream { render turbo_stream: turbo_stream.remove("loan-notice") }
      format.html { redirect_to root_path, status: :see_other }
    end
  end
end
