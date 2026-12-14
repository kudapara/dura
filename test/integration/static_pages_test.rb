require "test_helper"
require "rake"

# public/*.html are written by `bin/rails brand:static_pages`; they must stay
# self-contained, in the brand, and say what happened with one way forward.
class StaticPagesTest < ActiveSupport::TestCase
  PAGES = %w[400 404 406-unsupported-browser 422 500 offline].freeze

  test "every static page is self-contained and branded, light and dark" do
    PAGES.each do |name|
      html = Rails.public_path.join("#{name}.html").read
      assert_includes html, "brand:static_pages", "#{name}: generated, not hand-edited"
      assert_includes html, 'viewBox="58 -1490 3881 1512"', "#{name}: the wordmark, inline"
      assert_includes html, "--bg:#{Brand.light("bg")}", name
      assert_includes html, "--bg:#{Brand.dark("bg")}", name
      assert_includes html, "prefers-color-scheme:dark", name
      assert_equal 1, html.scan('class="btn"').size, "#{name}: one primary action"
      assert_equal 1, html.scan("<h1>").size, name
      assert_no_match(/<link rel="stylesheet"|<script src=|@import|Ruby on Rails|application owner/i, html, name)
    end
  end

  test "the static pages are up to date with the template" do
    before = PAGES.to_h { |n| [ n, Rails.public_path.join("#{n}.html").read ] }
    Rails.application.load_tasks unless Rake::Task.task_defined?("brand:static_pages")
    assert_output(/offline\.html/) { Rake::Task["brand:static_pages"].execute }
    PAGES.each { |n| assert_equal before[n], Rails.public_path.join("#{n}.html").read, "run bin/rails brand:static_pages" }
  end

  test "the offline page helps an installed app" do
    html = Rails.public_path.join("offline.html").read
    assert_includes html, 'addEventListener("online"'
    assert_includes html, "dura-pages-"
    assert_includes html, 'href="/guides"'
  end
end
