class InvoicePolicy < ApplicationPolicy
  def index? = true
  def show? = staff? || own_customer?(record.customer_id)
  def pdf? = show?
  def pay? = staff? || own_customer?(record.customer_id)
  def void? = admin?
  def run_billing? = admin?

  class Scope < Scope
    def resolve = user.staff? ? scope.all : scope.where(customer_id: user.customer_id)
  end
end
