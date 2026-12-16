# Server-side session row. The browser only holds an opaque random token in an
# encrypted HttpOnly cookie; the database stores its SHA-256 digest so a
# database leak does not expose usable tokens.
class Session < ApplicationRecord
  ABSOLUTE_TTL = 12.hours
  IDLE_TTL = 2.hours

  belongs_to :user

  scope :live, -> { where(revoked_at: nil).where("expires_at > ?", Clock.now) }

  def self.digest(token) = OpenSSL::Digest::SHA256.hexdigest(token.to_s)

  def self.start!(user:, ip_address:, user_agent:)
    token = SecureRandom.base58(43)
    session = create!(user:, token_digest: digest(token), ip_address:, user_agent: user_agent.to_s[0, 255],
                      expires_at: Clock.now + ABSOLUTE_TTL, last_seen_at: Clock.now)
    [ session, token ]
  end

  def self.find_live(token)
    return if token.blank?

    session = live.includes(:user).find_by(token_digest: digest(token))
    return unless session&.user&.active?
    return if session.last_seen_at < Clock.now - IDLE_TTL

    session
  end

  def touch_seen!
    update_column(:last_seen_at, Clock.now) if last_seen_at < Clock.now - 1.minute
  end

  def revoke! = update!(revoked_at: Clock.now)
end
