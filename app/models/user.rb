# Access account. Roles: admin (catalog, accounts, settings), attendant
# (customers, contracts, simulated payments) and customer (own data only).
class User < ApplicationRecord
  ROLES = %w[admin attendant customer].freeze
  STATUSES = %w[active disabled].freeze
  MIN_PASSWORD_LENGTH = 12

  has_secure_password
  belongs_to :customer, optional: true
  has_many :sessions, dependent: :delete_all

  normalizes :email, with: ->(value) { value.to_s.strip.downcase }
  normalizes :name, with: ->(value) { value.to_s.squish }

  validates :name, presence: true, length: { in: 2..120 }
  validates :email, presence: true, length: { maximum: 254 }, format: { with: URI::MailTo::EMAIL_REGEXP }
  validates :role, inclusion: { in: ROLES }
  validates :status, inclusion: { in: STATUSES }
  validates :password, length: { minimum: MIN_PASSWORD_LENGTH, maximum: 72 }, allow_nil: true
  validate :customer_link_matches_role
  validate :email_unique_case_insensitive

  scope :active, -> { where(status: "active") }

  ROLES.each { |r| define_method(:"#{r}?") { role == r } }

  def staff? = admin? || attendant?
  def active? = status == "active"

  def revoke_all_sessions!(except: nil)
    scope = sessions.where(revoked_at: nil)
    scope = scope.where.not(id: except.id) if except
    scope.update_all(revoked_at: Clock.now, updated_at: Clock.now)
  end

  private

  def customer_link_matches_role
    if customer? && customer_id.nil?
      errors.add(:customer, :blank)
    elsif !customer? && customer_id.present?
      errors.add(:customer, :must_be_blank_for_staff)
    end
  end

  def email_unique_case_insensitive
    return if email.blank?

    scope = User.where("lower(email) = ?", email)
    scope = scope.where.not(id: id) if persisted?
    errors.add(:email, :taken) if scope.exists?
  end
end
