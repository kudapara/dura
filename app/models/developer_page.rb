# Public developer docs at /developers: how to point an app or AI agent at
# Dura. Bodies are partials in app/views/developers/pages/_<slug>.html.erb and
# change through pull requests like code. Keep them true to docs/api.md and
# cli/dura when the API changes.
class DeveloperPage
  Heading = Data.define(:id, :text)

  PAGES = [
    { slug: "agents", title: "Connect your AI agent to Dura", nav: "Connect an agent",
      description: "Give an AI agent (Hermes, Claude Code, Codex, a custom GPT or your own bot) safe access to your Dura household: a token, the CLI or the API, and the house rules.",
      summary: "Three steps: make a token, give the agent the CLI or the API, paste the instructions." },
    { slug: "quickstart", title: "API quickstart: your first spend in five requests", nav: "API quickstart",
      description: "Make a Dura API token, read your household's table and record a spend with curl, then undo it. Five requests, ten minutes.",
      summary: "Token, table, spend, check, undo. Five requests with curl." },
    { slug: "cli", title: "The dura command line", nav: "CLI",
      description: "Install the dura CLI, log in with a token and run your household's money from a terminal: spends, cash-ins, moves, IOUs, cash counts, receipts and savings groups.",
      summary: "One Ruby file. Human output on a terminal, JSON for agents." },
    { slug: "api", title: "API reference", nav: "API reference",
      description: "Every Dura API endpoint: authentication, money and date rules, idempotent retries, errors, envelopes, spends, cash-ins, moves, IOUs, entries, receipt scans and savings groups.",
      summary: "Endpoints, objects, errors and the rules every client follows." },
    { slug: "recipes", title: "Recipes for agents", nav: "Recipes",
      description: "Ready-made jobs for an AI agent on Dura: the grocery run from receipts, a weekly money check-in, the month-end report, importing history and squaring up IOUs.",
      summary: "The grocery run, the weekly check-in, month end, importing history." }
  ].freeze

  attr_reader :slug, :title, :nav, :description, :summary

  def self.all = @all ||= PAGES.map { |attrs| new(**attrs) }.freeze

  def self.find(slug)
    all.find { |p| p.slug == slug.to_s } || raise(ActiveRecord::RecordNotFound, "No developer page #{slug}")
  end

  # Bump when the developer pages change meaningfully (sitemap lastmod).
  UPDATED = Date.new(2026, 12, 22)

  def initialize(slug:, title:, nav:, description:, summary:)
    @slug, @title, @nav, @description, @summary = slug, title, nav, description, summary
  end

  def to_param = slug
  def partial = "developers/pages/#{slug}"
  def source = @source ||= File.read(Rails.root.join("app/views/developers/pages/_#{slug}.html.erb"))

  def headings
    source.scan(%r{<h2 id="([^"]+)">(.*?)</h2>}m).map { |id, html| Heading.new(id: id, text: CGI.unescapeHTML(html.gsub(/<[^>]+>/, "")).squish) }
  end

  def next_page
    pages = self.class.all
    pages[pages.index(self) + 1]
  end
end
