# The Terms of Use and the Privacy Notice (Legal E-1). Public: no sign-in and
# no consent needed, since people read them before they agree.
class LegalController < ApplicationController
  allow_unauthenticated_access
  skip_household
  skip_consent_check

  private def public_page? = true
  layout "landing"

  def terms = show("terms")
  def privacy = show("privacy")

  private
    def show(slug)
      @document = LegalDocument.find(slug)
      render :show
    end
end
