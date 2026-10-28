# K-4 / Legal 5.1: nobody signed in reaches household records until they have
# given the current core consent. New people see the consent screen after
# sign-up, before their first household; existing people at their next
# request, before the table loads. Runs after authentication and before
# HouseholdScoped, so no household is even loaded for them.
#
# Controllers that must work without it (signing in and out, the consent
# screen itself, public pages, one-click unsubscribe, the export a person who
# says no can still take) call skip_consent_check.
module ConsentRequired
  extend ActiveSupport::Concern

  included do
    before_action :require_core_consent
    helper_method :consent_given?
  end

  class_methods do
    def skip_consent_check(**options)
      skip_before_action :require_core_consent, **options
    end
  end

  private
    def consent_given?
      return @consent_given if defined?(@consent_given)
      @consent_given = Current.user.present? && Current.user.core_consent?
    end

    def require_core_consent
      return unless authenticated?
      return if consent_given?

      if request.get? && request.format.html?
        session[:return_to_after_consent] = request.fullpath
      end
      respond_to do |format|
        format.html { redirect_to consent_path }
        format.any { head :forbidden }
      end
    end

    def after_consent_path
      path = session.delete(:return_to_after_consent).to_s
      path.start_with?("/") && !path.start_with?("//") ? path : root_path
    end
end
