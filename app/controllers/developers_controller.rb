# Public developer docs (/developers), the agent instructions file
# (/developers/agent.md) and the CLI download (/cli/dura). No sign-in needed.
class DevelopersController < ApplicationController
  allow_unauthenticated_access
  skip_household
  skip_consent_check

  private def public_page? = true
  layout "landing"

  def index
    @pages = DeveloperPage.all
  end

  def show
    @page = DeveloperPage.find(params[:slug])
  end

  # Plain markdown an agent can read and follow: "Read <url> and follow it."
  def agent
    expires_in 1.hour, public: true
    render "developers/agent", formats: :text, layout: false, content_type: "text/markdown"
  end

  # The single-file CLI: curl -fsSL <host>/cli/dura -o ~/.local/bin/dura
  def cli
    expires_in 1.hour, public: true
    send_file Rails.root.join("cli/dura"), type: "text/plain; charset=utf-8", disposition: "inline", filename: "dura"
  end
end
