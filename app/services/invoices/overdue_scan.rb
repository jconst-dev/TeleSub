module Invoices
  # Notifies overdue invoices once each and, when the policy is enabled,
  # suspends active contracts whose oldest overdue invoice exceeds the grace
  # period. No fines or interest are applied.
  module OverdueScan
    module_function

    def call(today: Clock.today)
      notified = 0
      Invoice.overdue(today).includes(:customer).find_each do |invoice|
        id = Notification.deliver!(customer: invoice.customer, kind: "invoice_overdue", dedup_key: "invoice_overdue:#{invoice.id}",
                                   title: "Fatura demonstrativa #{invoice.number} vencida",
                                   body: "Venceu em #{I18n.l(invoice.due_on)}. Valor #{Formatting.brl(invoice.total_cents)}.",
                                   data: { invoice_id: invoice.id })
        notified += 1 if id
      end

      suspended = 0
      settings = AppSetting.instance
      if settings.auto_suspend_enabled
        cutoff = today - settings.suspension_grace_days
        ids = Subscription.where(status: "active")
                          .where(id: Invoice.where(status: "open").where("due_on < ?", cutoff).select(:subscription_id)).pluck(:id)
        ids.each do |id|
          Transactional.run do
            subscription = Subscription.lock.find(id)
            still_late = subscription.invoices.where(status: "open").where("due_on < ?", cutoff).exists?
            next unless subscription.active? && still_late

            Subscriptions::Suspend.suspend!(subscription, actor: nil, reason: "Inadimplência além da carência de #{settings.suspension_grace_days} dias", today:)
            suspended += 1
          end
        end
      end
      { notified:, suspended: }
    end
  end
end
