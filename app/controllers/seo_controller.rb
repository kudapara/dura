# robots.txt, sitemap.xml and llms.txt for search engines and AI assistants.
# Generated so the URLs always carry the host the site is served from.
class SeoController < ApplicationController
  allow_unauthenticated_access
  skip_household
  skip_consent_check

  private def public_page? = true

  # Signed-in pages redirect to sign-in anyway; keeping crawlers out of them
  # saves crawl budget. Sign-in and sign-up stay crawlable on purpose: they carry
  # <meta name="robots" content="noindex"> (app layout), which a crawler can only
  # obey if robots.txt lets it fetch the page.
  PRIVATE_PATHS = %w[
    /passwords /magic_link /invitations /join /households /account /devices
    /envelopes /cash_ins /settlements /entries /receipts /receipt_scans /receipt_address /tour /piggy
    /coach /month_summary /export /settings /count_everything /memberships /join_code /funding_sources
    /insights /uploads /rails/
  ].freeze

  # Bump when the landing page content changes meaningfully.
  LANDING_UPDATED = Date.new(2026, 10, 6)

  def robots
    expires_in 1.hour, public: true
    body = [ "User-agent: *", "Allow: /", *PRIVATE_PATHS.map { |p| "Disallow: #{p}" }, "", "Sitemap: #{sitemap_url(format: :xml)}", "" ]
    render plain: body.join("\n")
  end

  def sitemap
    expires_in 1.hour, public: true
    @guides = Guide.all
    @developer_pages = DeveloperPage.all
    @legal_documents = LegalDocument.all
    @home_updated = LANDING_UPDATED
    respond_to { |format| format.xml }
  end

  def llms
    expires_in 1.hour, public: true
    @guides = Guide.all
    @developer_pages = DeveloperPage.all
    render formats: :text, content_type: "text/plain"
  end
end
