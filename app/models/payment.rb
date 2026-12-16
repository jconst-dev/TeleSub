# Simulated payment. No bank, card or PIX data is ever requested or stored.
class Payment < ApplicationRecord
  STATUSES = %w[pending succeeded failed].freeze

  belongs_to :invoice
  belongs_to :actor, class_name: "User", optional: true

  STATUSES.each { |s| define_method(:"#{s}?") { status == s } }
end
