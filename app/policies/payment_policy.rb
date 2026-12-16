class PaymentPolicy < ApplicationPolicy
  def index? = true
  def resolve? = staff?

  class Scope < Scope
    def resolve
      user.staff? ? scope.all : scope.joins(:invoice).where(invoices: { customer_id: user.customer_id })
    end
  end
end
