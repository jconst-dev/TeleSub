# Counts failed sign-ins per e-mail (strict) and per IP (lenient, because many
# users can share one address behind NAT). Successful sign-in clears the
# e-mail counter. Responses stay generic to avoid account enumeration.
module LoginThrottle
  WINDOW = 15.minutes
  MAX_PER_EMAIL = 5
  MAX_PER_IP = 50

  module_function

  def blocked?(email:, ip:)
    count(email_key(email)) >= MAX_PER_EMAIL || count(ip_key(ip)) >= MAX_PER_IP
  end

  def record_failure(email:, ip:)
    [ email_key(email), ip_key(ip) ].each do |key|
      Rails.cache.write(key, 0, expires_in: WINDOW, unless_exist: true)
      Rails.cache.increment(key, 1, expires_in: WINDOW)
    end
  end

  def reset(email:) = Rails.cache.delete(email_key(email))

  def count(key) = Rails.cache.read(key, raw: true).to_i

  def email_key(email) = "login-fail:email:#{OpenSSL::Digest::SHA256.hexdigest(email.to_s.strip.downcase)}"
  def ip_key(ip) = "login-fail:ip:#{ip}"
end
