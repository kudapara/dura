class ApplicationController < ActionController::Base
  include Authentication
  # Before HouseholdScoped: no household is loaded until core consent is given.
  include ConsentRequired
  include HouseholdScoped

  # Only allow modern browsers supporting webp images, web push, badges, import maps, CSS nesting, and CSS :has.
  # Public pages (landing, guides, robots, sitemap) stay open to every browser and crawler.
  allow_browser versions: :modern, unless: :public_page?

  # Changes to the importmap will invalidate the etag for HTML responses
  stale_when_importmap_changes

  rescue_from Ledger::Error, with: :render_ledger_error

  private
    def public_page? = false

    # Ledger validation failures re-render the current form with the message.
    def render_ledger_error(error)
      @error = error.message
      prepare_form if respond_to?(:prepare_form, true)
      render action_name == "create" ? :new : :edit, status: :unprocessable_entity
    end

    # Sheet forms answer with Turbo Streams: close the sheet, refresh the table
    # parts for the acting user straight away, then run the effects.
    def render_ledger_success(entry, effects: [])
      if turbo_frame_request?
        @snapshot = Ledger::Snapshot.new(Current.household)
        @entry = entry
        @effects = effects
        render "shared/ledger_success", formats: :turbo_stream
      else
        flash[:effects] = effects.to_json
        redirect_to safe_return_to || root_path, status: :see_other
      end
    end

    def safe_return_to
      path = params[:return_to].to_s
      path if path.start_with?("/") && !path.start_with?("//")
    end
end
