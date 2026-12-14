# frozen_string_literal: true

class User < ApplicationRecord
  include Statisticable
  include Bitfields

  bitfield :flags,
           1 => :hide_public_profile,
           2 => :disable_reminders,
           4 => :disable_autoreply_notifications

  bitfield :autosuggest,
           1 => :from_exif,
           2 => :from_proximity,
           4 => :from_recognition,
           8 => :from_history

  enum :access, { to_delete: -100, disabled: -99, user: 0, community: 1, studi: 2, admin: 42 }
  enum :analyzer, {
    "gemini-3.1-flash-lite" => 0, # input $0.25, output $1.50 Paid Tier, per 1M tokens in USD https://aistudio.google.com/docs/pricing#gemini-3.1-flash-lite
    "gemini-3.5-flash-lite" => 1, # input $0.30, output $2.50 Paid Tier, per 1M tokens in USD https://aistudio.google.com/docs/pricing#gemini-3.5-flash-lite
    "no_analyzer" => 2,
  }

  geocoded_by :geocode_address, language: proc { |_model| I18n.locale }, no_annotations: true
  after_validation :geocode, if: :geocode_address_changed?
  before_validation :defaults

  belongs_to :district, optional: true, foreign_key: :zip, primary_key: :zip
  has_many :bulk_uploads, -> { order(created_at: :desc) }, dependent: :destroy
  has_many :exports, -> { order(created_at: :desc) }, dependent: :destroy
  has_many :notices, -> { order(created_at: :desc) }, dependent: :destroy
  has_many :replies, -> { order(created_at: :desc) }, through: :notices
  has_many :snippets, -> { order(:priority, [{ created_at: :desc }]) }, dependent: :destroy
  has_many :blueprints, -> { order(created_at: :desc) }, dependent: :destroy
  has_many :authorizations, -> { order(created_at: :desc) }, dependent: :destroy
  has_many :passkeys, dependent: :destroy
  has_many :photos_attachments, through: :notices

  has_one_attached :signature

  accepts_nested_attributes_for :authorizations

  normalizes :email, with: ->(email) { email.strip.downcase }
  normalizes :zip, with: lambda(&:strip)

  validates :nickname, :email, :token, :name, :street, :city, presence: true
  validates :email, :token, uniqueness: true
  validates :email, "valid_email_2/email": { mx: true, disposable_with_allow_list: true, deny_list: true }
  validates :zip, presence: true, zip: true
  validates :name, format: { with: /\D+\s+\D/ }

  scope :last_login_since, ->(date) { where("last_login > ?", date) }
  scope :since, ->(date) { where("created_at > ?", date) }
  scope :for_public, -> { not_hide_public_profile }
  scope :active, -> { where("access >= 0") }

  def self.from_param(token)
    find_by!(token:)
  end

  def to_param
    token
  end

  def merge(source)
    User.transaction do
      source.notices.update_all(user_id: id)
      source.bulk_uploads.update_all(user_id: id)
    end
  end

  def counter
    @counter ||= Counter.new(self)
  end

  def favorite_tbnrs(max: 10)
    @favorite_tbnrs ||= notices.since(6.month.ago).reorder("count(tbnr) DESC").group(:tbnr).limit(max).pluck(:tbnr)

    (@favorite_tbnrs + Charge::FAVS).uniq.first(max)
  end

  def registration_suggestions(registrations)
    notices.active
      .where(registration: registrations)
      .order(updated_at: :desc)
      .pluck(:registration, :brand, :color)
      .each_with_object({}) { |(reg, brand, color), h| h[reg] ||= { brand: brand.presence, color: color.presence } }
  end

  def validate!
    auth = authorizations.find_or_initialize_by(provider: "email")
    auth.update!(uid: email_uid)

    self.validation_date = Time.now
    save(validate: false)
  end

  def email_uid
    Digest::SHA256.new.hexdigest(email)
  end

  def validated?
    validation_date.present?
  end

  def geocode_address
    "#{street}, #{zip}, #{city}, Deutschland"
  end

  def house_number
    street[/(\d+\w?)$/, 1]
  end

  def geocode_address_changed?
    street_changed? || zip_changed? || city_changed?
  end

  def full_address
    "#{"#{appendix}, " if appendix.present?}#{street}, #{zip} #{city}"
  end

  def first_name
    name[/(\S+)\s+(\S+)/, 1]
  end

  def last_name
    name[/(\S+)\s+(\S+)/, 2] || name
  end

  def street_without_housenumber
    street.gsub(/(.+) (\d+\w?)$/, '\1')
  end

  def housenumber
    street.gsub(/(.+) (\d+\w?)$/, '\2')
  end

  def to_label
    "#{nickname} (#{email})"
  end

  def public_nickname
    hide_public_profile? ? "Anonymous #{nickname.first.upcase}" : nickname
  end

  def wegli_email
    "#{token}@anzeige.weg.li"
  end

  def coordinates?
    latitude? && longitude?
  end

  def map_data
    return { latitude: 53.6090811, longitude: 13.6022952 } unless coordinates?

    { latitude:, longitude: }
  end

  def statistics
    {
      notices: notices.count,
      incomplete: notices.incomplete.count,
      open: notices.open.count,
      shared: notices.shared.count,
    }
  end

  def leaderboard_positions
    daily =
      Notice
        .shared
        .since(Time.zone.now.beginning_of_day)
        .group(:user_id)
        .order(count_all: :desc)
        .count
    weekly =
      Notice
        .shared
        .since(Time.zone.now.beginning_of_week)
        .group(:user_id)
        .order(count_all: :desc)
        .count
    monthly =
      Notice
        .shared
        .since(Time.zone.now.beginning_of_month)
        .group(:user_id)
        .order(count_all: :desc)
        .count
    yearly =
      Notice
        .shared
        .since(Time.zone.now.beginning_of_year)
        .group(:user_id)
        .order(count_all: :desc)
        .count
    alltime = Notice.group(:user_id).order(count_all: :desc).count

    @positions = [
      [
        "daily",
        daily.keys.index(id).to_i,
        daily[id].to_i,
        daily.first&.last.to_i,
      ],
      [
        "weekly",
        weekly.keys.index(id).to_i,
        weekly[id].to_i,
        weekly.first&.last.to_i,
      ],
      [
        "monthly",
        monthly.keys.index(id).to_i,
        monthly[id].to_i,
        monthly.first&.last.to_i,
      ],
      [
        "yearly",
        yearly.keys.index(id).to_i,
        yearly[id].to_i,
        yearly.first&.last.to_i,
      ],
      [
        "alltime",
        alltime.keys.index(id).to_i,
        alltime[id].to_i,
        alltime.first&.last.to_i,
      ],
    ]
  end

  def rotate_token!
    self.api_token = SecureRandom.hex(32)
    save!
  end

  private

  def normalize
    self.email = email.to_s.downcase
  end

  def defaults
    self.token ||= SecureRandom.hex(16)
    self.api_token ||= SecureRandom.hex(32)
  end

  class << self
    def authenticated_with_token(id, stored_token)
      user = find_by_id(id)
      user && user.token == stored_token ? user : nil
    end
  end
end
