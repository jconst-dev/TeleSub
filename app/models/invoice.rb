# Demonstration invoice. Not a fiscal document and not a bank slip.
# Stored statuses: draft, open, paid, void. "Overdue" is derived: an open
# invoice whose due date is before the commercial today (single source of
# truth, no stored flag to drift).
class Invoice < ApplicationRecord
  STATUSES = %w[draft open paid void].freeze

  belongs_to :customer
  belongs_to :subscription
  belongs_to :voided_by, class_name: "User", optional: true
  has_many :items, -> { order(:position) }, class_name: "InvoiceItem", dependent: :restrict_with_exception
  has_many :payments, -> { order(:id) }, dependent: :restrict_with_exception

  scope :overdue, ->(today = Clock.today) { where(status: "open").where("due_on < ?", today) }

  STATUSES.each { |s| define_method(:"#{s}?") { status == s } }

  def overdue?(today = Clock.today) = open? && due_on < today

  def display_status(today = Clock.today) = overdue?(today) ? "overdue" : status

  def self.next_number(issued_on)
    seq = connection.select_value("SELECT nextval('invoice_number_seq')")
    format("TS-%<year>d-%<seq>06d", year: issued_on.year, seq:)
  end
end
