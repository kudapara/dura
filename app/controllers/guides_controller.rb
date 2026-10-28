# Public help articles, served with the landing layout. No sign-in needed.
class GuidesController < ApplicationController
  allow_unauthenticated_access
  skip_household
  skip_consent_check

  private def public_page? = true
  layout "landing"

  def index
    @guides = Guide.all
  end

  def show
    @guide = Guide.find(params[:slug])
  end
end
