# Public help articles ("guides"). Metadata lives in config/guides.yml; each
# body is the view partial app/views/guides/articles/_<slug>.html.erb. They are
# plain files in the repo, so a guide changes through a pull request like code.
#
# Release notes are guides too, in the "Releases" category: one article per
# release, listed newest first after the reading-order guides, with an
# optional FAQ and links to the previous and next release.
class Guide
  WORDS_PER_MINUTE = 220
  RELEASES = "Releases"
  CATEGORIES = [ "Money basics", "Using Dura", "Make it fun", RELEASES ].freeze
  # Section headings on /guides, where they differ from the category name.
  SECTION_TITLES = { RELEASES => "What's new" }.freeze

  Faq = Data.define(:q, :a)
  Heading = Data.define(:id, :text)

  attr_reader :slug, :title, :seo_title, :description, :category, :summary, :published, :updated, :faq

  def self.all
    Rails.env.local? ? load_all : (@all ||= load_all)
  end

  def self.find(slug)
    all.find { |g| g.slug == slug.to_s } || raise(ActiveRecord::RecordNotFound, "No guide #{slug}")
  end

  # Releases, newest first.
  def self.releases = all.select(&:release?)

  def self.section_title(category) = SECTION_TITLES.fetch(category, category)

  # Guides keep their reading order from guides.yml. Releases follow, newest
  # first whatever their order in the file. guides.yml keeps releases oldest
  # first, so on the same date the one further down the file is the newer.
  def self.arrange(guides)
    releases, others = guides.partition(&:release?)
    (others + releases.each_with_index.sort_by { |g, i| [ -g.published.jd, -i ] }.map(&:first)).freeze
  end

  def self.load_all
    arrange(YAML.load_file(Rails.root.join("config/guides.yml"), permitted_classes: [ Date ]).map { |attrs| new(**attrs.symbolize_keys) })
  end
  private_class_method :load_all

  def initialize(slug:, title:, seo_title:, description:, category:, summary:, published:, faq: [], updated: nil)
    @slug, @title, @seo_title, @description, @category, @summary = slug, title, seo_title, description, category, summary
    @published = published.to_date
    @updated = (updated || published).to_date
    @faq = Array(faq).map { |f| Faq.new(q: f.fetch("q"), a: f.fetch("a")) }
  end

  def to_param = slug
  def partial = "guides/articles/#{slug.underscore}"
  def source = @source ||= File.read(Rails.root.join("app/views/guides/articles/_#{slug.underscore}.html.erb"))

  def text = @text ||= CGI.unescapeHTML(source.gsub(/<[^>]+>/, " ")).squish
  def words = text.split.size
  def reading_minutes = (words.to_f / WORDS_PER_MINUTE).ceil

  def release? = category == RELEASES

  # The release before this one (older) and after it (newer). nil at either
  # end, and for ordinary guides.
  def previous_release = release_at(+1)
  def next_release = release_at(-1)

  # The H2s of the article, for the "On this page" list. The FAQ is listed too.
  def headings
    source.scan(%r{<h2 id="([^"]+)">(.*?)</h2>}m).map { |id, html| Heading.new(id: id, text: CGI.unescapeHTML(html.gsub(/<[^>]+>/, "")).squish) }
  end

  # Up to three other guides: same category first, then reading order. Release
  # notes are never suggested here; a release links its neighbours instead.
  def related(limit: 3)
    others = self.class.all.reject { |g| g.slug == slug || g.release? }
    (others.select { |g| g.category == category } + others.reject { |g| g.category == category }).first(limit)
  end

  private

  def release_at(step)
    return unless release?
    list = self.class.releases
    i = list.index { |g| g.slug == slug } + step
    list[i] if i.between?(0, list.size - 1)
  end
end
