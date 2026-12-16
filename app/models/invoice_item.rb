class InvoiceItem < ApplicationRecord
  belongs_to :invoice
  belongs_to :subscription_item, optional: true
  belongs_to :discount, optional: true
end
