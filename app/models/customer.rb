# Commercial customer record (the original challenge's "User"). Minimal
# personal data by design: name, e-mail and age or birth date.
class Customer < ApplicationRecord
  MIN_AGE = 18
  STATUSES = %w[active inactive].freeze

  has_many :subscriptions, dependent: :restrict_with_exception
  has_many :invoices, dependent: :restrict_with_exception
  has_many :notifications, dependent: :restrict_with_exception
  has_one :user, dependent: :restrict_with_exception

  normalizes :email, with: ->(value) { value.to_s.strip.downcase }
  normalizes :name, with: ->(value) { value.to_s.squish }

  validates :name, presence: true, length: { in: 2..120 }
  validates :email, presence: true, length: { maximum: 254 }, format: { with: URI::MailTo::EMAIL_REGEXP }
  validates :status, inclusion: { in: STATUSES }
  validates :age, numericality: { only_integer: true, greater_than_or_equal_to: MIN_AGE, less_than_or_equal_to: 130 }, allow_nil: true
  validate :age_or_birth_date_present
  validate :birth_date_rules
  validate :email_unique_case_insensitive

  scope :search, lambda { |term|
    next all if term.blank?

    like = "%#{sanitize_sql_like(term.downcase)}%"
    where("lower(name) LIKE :q OR lower(email) LIKE :q", q: like)
  }

  # Age as of a commercial date: derived from birth_date when present,
  # otherwise the legacy stored age (kept as recorded, never back-filled).
  # A Feb 29 birthday is reached on Mar 1 in common years (Código Civil,
  # art. 132 §3: a missing day in the month counts as the following day).
  def age_on(date = Clock.today)
    return age if birth_date.nil?

    years = date.year - birth_date.year
    years -= 1 if date < anniversary_in(date.year)
    years
  end

  def active? = status == "active"

  private

  def anniversary_in(year)
    return Date.new(year, 3, 1) if birth_date.month == 2 && birth_date.day == 29 && !Date.leap?(year)

    Date.new(year, birth_date.month, birth_date.day)
  end

  def age_or_birth_date_present
    errors.add(:base, :age_or_birth_date_required) if age.nil? && birth_date.nil?
  end

  def birth_date_rules
    return if birth_date.nil?

    if birth_date > Clock.today
      errors.add(:birth_date, :in_future)
    elsif age_on < MIN_AGE
      errors.add(:birth_date, :underage, count: MIN_AGE)
    elsif birth_date < Date.new(1890, 1, 1)
      errors.add(:birth_date, :invalid)
    end
  end

  def email_unique_case_insensitive
    return if email.blank?

    scope = Customer.where("lower(email) = ?", email)
    scope = scope.where.not(id: id) if persisted?
    errors.add(:email, :taken) if scope.exists?
  end
end
