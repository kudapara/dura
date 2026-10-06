# Public help articles ("guides"). Metadata lives in config/guides.yml; each
# body is the view partial app/views/guides/articles/_<slug>.html.erb. They are
# plain files in the repo, so a guide changes through a pull request like code.
class Guide
  WORDS_PER_MINUTE = 220
  CATEGORIES = [ "Money basics", "Using Dura", "Make it fun" ].freeze

  Faq = Data.define(:q, :a)
  Heading = Data.define(:id, :text)

  attr_reader :slug, :title, :seo_title, :description, :category, :summary, :published, :updated, :faq

  def self.all
    Rails.env.local? ? load_all : (@all ||= load_all)
  end

  def self.find(slug)
    all.find { |g| g.slug == slug.to_s } || raise(ActiveRecord::RecordNotFound, "No guide #{slug}")
  end

  def self.load_all
    YAML.load_file(Rails.root.join("config/guides.yml"), permitted_classes: [ Date ]).map { |attrs| new(**attrs.symbolize_keys) }.freeze
  end
  private_class_method :load_all

  def initialize(slug:, title:, seo_title:, description:, category:, summary:, published:, faq:, updated: nil)
    @slug, @title, @seo_title, @description, @category, @summary = slug, title, seo_title, description, category, summary
    @published = published.to_date
    @updated = (updated || published).to_date
    @faq = faq.map { |f| Faq.new(q: f.fetch("q"), a: f.fetch("a")) }
  end

  def to_param = slug
  def partial = "guides/articles/#{slug.underscore}"
  def source = @source ||= File.read(Rails.root.join("app/views/guides/articles/_#{slug.underscore}.html.erb"))

  def text = @text ||= CGI.unescapeHTML(source.gsub(/<[^>]+>/, " ")).squish
  def words = text.split.size
  def reading_minutes = (words.to_f / WORDS_PER_MINUTE).ceil

  # The H2s of the article, for the "On this page" list. The FAQ is listed too.
  def headings
    source.scan(%r{<h2 id="([^"]+)">(.*?)</h2>}m).map { |id, html| Heading.new(id: id, text: CGI.unescapeHTML(html.gsub(/<[^>]+>/, "")).squish) }
  end

  # Up to three other guides: same category first, then reading order.
  def related(limit: 3)
    others = self.class.all.reject { |g| g.slug == slug }
    (others.select { |g| g.category == category } + others.reject { |g| g.category == category }).first(limit)
  end
end
