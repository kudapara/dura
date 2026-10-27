require "test_helper"
load Rails.root.join("cli/dura").to_s unless defined?(Dura::CLI)

# /developers: public docs for pointing an AI agent or app at Dura, the agent
# instructions file and the CLI download. Signed out, any browser or crawler.
class DeveloperPagesTest < ActionDispatch::IntegrationTest
  test "the developer hub links every page and hands out the agent prompt" do
    get developers_path
    assert_response :success
    assert_select "h1", /agent/
    assert_select "link[rel=canonical][href=?]", developers_url
    DeveloperPage.all.each { |page| assert_select "a[href=?]", developer_page_path(page) }
    assert_select "textarea[data-copy-target=source]", text: /#{Regexp.escape(developer_agent_instructions_url)}/
    assert_select "pre", text: /#{Regexp.escape(cli_download_url)}/
    assert_select "nav.nav-links a[href=?][aria-current=page]", developers_path
  end

  test "every developer page renders with its table of contents and structured data" do
    DeveloperPage.all.each do |page|
      get developer_page_path(page)
      assert_response :success, page.slug
      assert_select "h1", page.title
      assert_select "link[rel=canonical][href=?]", developer_page_url(page)
      assert page.headings.size >= 3, "#{page.slug} needs sections"
      page.headings.each { |h| assert_select ".toc a[href=?]", "##{h.id}" }
      assert_includes response.body, "TechArticle"
      assert_not response.body.include?("localhost:3000"), "#{page.slug} hard-codes a host"
    end
  end

  test "unknown developer pages are 404s" do
    get "/developers/nope"
    assert_response :not_found
  end

  test "agent.md is markdown an agent can follow, with this host's URLs" do
    get developer_agent_instructions_path
    assert_response :success
    assert_equal "text/markdown", response.media_type
    assert response.body.start_with?("---\nname: dura\n"), "skill front matter first"
    assert_includes response.body, "#{root_url.chomp("/")}/api/v1"
    assert_includes response.body, cli_download_url
    assert_includes response.body, "Idempotency-Key"
  end

  test "the CLI downloads as the real file" do
    get cli_download_path
    assert_response :success
    assert File.read(Rails.root.join("cli/dura")) == response.body.dup.force_encoding("UTF-8"), "served file differs"
    assert response.body.start_with?("#!/usr/bin/env ruby")
  end

  test "every command and API path the docs mention exists" do
    commands = Dura::CLI::COMMANDS.keys + Dura::CLI::ALIASES.keys
    sources = DeveloperPage.all.map(&:source).join("\n") + Rails.root.join("app/views/developers/agent.text.erb").read
    sources.scan(/\bdura (?:--(?:idempotency-key|household|url) (?:"[^"]*"|\S+) )*(?:--(?:json|human) )?([a-z][a-z-]+)/).flatten.uniq.each do |command|
      next if %w[help version].include?(command)
      assert_includes commands, command, "docs mention `dura #{command}`, which doesn't exist"
    end

    routes = Rails.application.routes.routes.map { |r| r.path.spec.to_s.delete_suffix("(.:format)") }
      .select { |p| p.start_with?("/api/v1/") }.map { |p| Regexp.new("\\A#{p.gsub(/:[a-z_]+/, "[^/]+")}\\z") }
    sources.scan(%r{(?:GET|POST|PATCH|PUT|DELETE) (/[a-z0-9_/:]+)}).flatten.uniq.each do |path|
      full = "/api/v1#{path.delete_suffix("/")}"
      assert routes.any? { |r| r.match?(full) }, "docs mention #{path}, which isn't a route"
    end
  end

  test "llms.txt points agents at the instructions and developer docs" do
    get "/llms.txt"
    assert_includes response.body, developer_agent_instructions_url
    DeveloperPage.all.each { |page| assert_includes response.body, developer_page_url(page) }
  end
end
