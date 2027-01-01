class User < ApplicationRecord
  has_secure_password
  # Sound starts off for new people (design audit core.md F2, BRAND.md Sound):
  # a money app should not chime in a meeting before it is asked to. The
  # column's database default is still true; this overrides it for new
  # records without a migration, and existing users keep their choice.
  attribute :sound_enabled, :boolean, default: false
  has_many :sessions, dependent: :destroy
  has_many :memberships, dependent: :destroy
  has_many :households, through: :memberships
  # One row per installed PWA that allowed notifications.
  has_many :web_push_subscriptions, dependent: :destroy
  has_many :notifications, dependent: :delete_all
  has_many :notification_preferences, dependent: :delete_all
  # The user's private pocket (created on first use by Users::Pocket).
  has_one :pocket, class_name: "Household", foreign_key: :pocket_owner_id, inverse_of: :pocket_owner
  # Written consent audit trail (append-only; see Consent). No dependent and
  # no foreign key: the rows outlive a closed account for up to 3 years
  # (Users::Closure.purge_expired_consents!).
  has_many :consents
  # Set on a "former member" stand-in only: the user row that keeps a closed
  # account's first name on the records it made in this household (E-6, see
  # Users::Closure). Stand-ins can't sign in and get no email.
  belongs_to :former_member_of, class_name: "Household", optional: true

  # Core consent (5.1): required before Dura stores or shows household records.
  def core_consent? = Consent.active?(self, :core)
  # AI consent (5.2) counts only on top of an active core consent.
  def ai_consent? = core_consent? && Consent.active?(self, :ai)

  # Enabled people whose current answers are yes to both core and AI. Evaluated
  # in SQL at the time of use, so a withdrawal takes effect on the next request.
  scope :with_ai_consent, -> {
    enabled.where(id: Consent.active_user_ids(:core)).where(id: Consent.active_user_ids(:ai))
  }

  # Single use: redeeming a link stamps magic_login_used_at, which changes the
  # token's embedded value. (Keying off sessions was wrong: signing out deletes
  # the session and re-validates the link.)
  generates_token_for :magic_login, expires_in: 15.minutes do
    magic_login_used_at&.to_f
  end

  def consume_magic_login!
    update_column(:magic_login_used_at, Time.current)
  end

  # Weekly digest email: on by default, one switch for all of a user's
  # households. The unsubscribe link in each email carries this token; it never
  # expires, so old emails keep working, and it only ever names its own user.
  generates_token_for :digest_unsubscribe

  scope :digest_subscribed, -> { where(weekly_digest_opted_out_at: nil) }

  def digest_subscribed? = weekly_digest_opted_out_at.nil?

  def unsubscribe_from_digest!
    update_column(:weekly_digest_opted_out_at, Time.current) if digest_subscribed?
  end

  def subscribe_to_digest!
    update_column(:weekly_digest_opted_out_at, nil)
  end

  # Dura news (product announcements, AnnouncementsMailer). Legal E-8 / POPIA
  # s69(3): on by default, and every news email carries a one-click link to
  # stop it. The token never expires, so old emails keep working, and it only
  # ever names its own user.
  generates_token_for :news_unsubscribe

  scope :news_subscribed, -> { where(news_opted_out_at: nil) }

  def news_subscribed? = news_opted_out_at.nil?

  def unsubscribe_from_news!
    update_column(:news_opted_out_at, Time.current) if news_subscribed?
  end

  def subscribe_to_news!
    update_column(:news_opted_out_at, nil)
  end

  # Bill reminders (email and web push): on by default, one switch for all of
  # a user's households. "how early" is the first nudge; a nudge still goes out
  # the day before and on the day while a bill is unpaid. The time of day is
  # read in each household's own time zone.
  BILL_REMINDER_AT = /\A([01]\d|2[0-3]):[0-5]\d\z/

  validates :bill_reminder_at, format: { with: BILL_REMINDER_AT }
  validates :bill_reminder_days_before, numericality: { only_integer: true, in: 1..14 }

  generates_token_for :bill_reminder_unsubscribe

  scope :bill_reminders_subscribed, -> { where(bill_reminder_opted_out_at: nil) }

  def bill_reminders_subscribed? = bill_reminder_opted_out_at.nil?

  def unsubscribe_from_bill_reminders!
    update_column(:bill_reminder_opted_out_at, Time.current) if bill_reminders_subscribed?
  end

  def subscribe_to_bill_reminders! = update_column(:bill_reminder_opted_out_at, nil)

  # The nudges, earliest first: "how early", the day before, the day itself.
  def reminder_offsets = [ bill_reminder_days_before, 1, 0 ].uniq.sort.reverse
  def reminder_hour = bill_reminder_at.to_s.split(":").first.to_i
  def reminder_minute = bill_reminder_at.to_s.split(":").last.to_i

  # Quiet hours: activity pushes wait until the morning (Notifications::Push).
  # The clock is the household's the notification is about.
  validates :quiet_hours_start, :quiet_hours_end, format: { with: BILL_REMINDER_AT }

  # When quiet hours end, if `now` is inside them in `zone`; nil otherwise.
  def quiet_until(now = Time.current, zone: Time.zone)
    return unless quiet_hours_enabled && quiet_hours_start != quiet_hours_end

    local = now.in_time_zone(zone)
    clock = ->(day, text) { day.in_time_zone(zone).change(hour: text[0, 2].to_i, min: text[3, 2].to_i) }
    [ local.to_date - 1, local.to_date ].each do |day|
      from = clock.(day, quiet_hours_start)
      to = clock.(day, quiet_hours_end)
      to += 1.day if to <= from
      return to if local >= from && local < to
    end
    nil
  end

  # How the table looks to this person, in every household they open (pockets
  # included). Display only and per user: in a shared household one member's
  # choice never changes another's table. The cards themselves are the same
  # HTML for everyone (Ledger::Broadcaster pushes one render to all members);
  # the style is a data attribute on the table container, switched by CSS.
  TABLE_STYLES = %w[grid list groups].freeze
  # Offered in Settings and on /arrange, in this order.
  PICKABLE_TABLE_STYLES = TABLE_STYLES

  validates :table_style, inclusion: { in: TABLE_STYLES }

  # The style the table is drawn in (data-table-style on section.tbl).
  def table_layout = table_style

  # Appearance (Settings > Appearance), rendered on <html> as data-accent,
  # data-theme and data-motion in every layout this user sees. Per user and
  # display only. The order here is the order of the Settings picker.
  ACCENTS = {
    "jacaranda" => "Jacaranda", "kariba" => "Kariba", "baobab" => "Baobab", "msasa" => "Msasa",
    "flamelily" => "Flame lily", "maize" => "Maize", "ink" => "Ink"
  }.freeze
  APPEARANCES = %w[system light dark].freeze
  MOTIONS = %w[system reduced].freeze
  # theme-color for the browser chrome: the page background of each appearance.
  THEME_COLORS = { "light" => "#F6F8FB", "dark" => "#0A0F17" }.freeze

  validates :accent, inclusion: { in: ACCENTS.keys }
  validates :appearance, inclusion: { in: APPEARANCES }
  validates :motion, inclusion: { in: MOTIONS }

  def reduced_motion? = motion == "reduced"

  normalizes :email_address, with: ->(e) { e.strip.downcase }
  normalizes :first_name, with: ->(n) { n.to_s.strip }

  validates :email_address, presence: true, uniqueness: true, format: { with: URI::MailTo::EMAIL_REGEXP }
  validates :first_name, presence: true, length: { maximum: 40 }
  validates :password, length: { minimum: 8 }, allow_nil: true

  validates :visa_sub, uniqueness: true, allow_nil: true

  # Accounts that can sign in (web and API). disabled_at switches one off.
  scope :enabled, -> { where(disabled_at: nil) }

  # Visa users without a verified email get an address nobody can receive
  # mail at, so an unverified email is never stored against an account.
  # Kept on purpose after the rename to Muchiround ID: these addresses are stored
  # against real accounts, and changing the domain would detach people from them.
  VISA_PLACEHOLDER_DOMAIN = "users.visa.muchiround.invalid".freeze

  def self.visa_placeholder_email(sub)
    "visa-#{Digest::SHA256.hexdigest(sub.to_s).first(24)}@#{VISA_PLACEHOLDER_DOMAIN}"
  end

  def disabled? = disabled_at.present?
  def visa_linked? = visa_sub.present?
  def former_member? = former_member_of_id.present?
  def closure_requested? = closure_requested_at.present?
  def reachable_by_email?
    !email_address.end_with?("@#{VISA_PLACEHOLDER_DOMAIN}", "@#{Users::Closure::FORMER_MEMBER_DOMAIN}")
  end

  def display_name
    first_name.presence || email_address.split("@").first
  end
end
