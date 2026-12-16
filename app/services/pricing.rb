# Pure pricing functions. Inputs are explicit snapshots (integer cents,
# dates); nothing here reads the catalog or trusts a client-side total.
module Pricing
  Line = Struct.new(:kind, :description, :amount_cents, :ref, keyword_init: true)
  Breakdown = Struct.new(:lines, :subtotal_cents, :discount_cents, :adjustments_cents, :total_cents, :currency, keyword_init: true)

  module_function

  # recurring: array of objects responding to description, unit_price_cents
  # and catalog_ref. adjustments: signed cents already rounded per line.
  def breakdown(recurring:, discount: nil, on: Clock.today, adjustments: [])
    lines = recurring.map do |item|
      validate_cents!(item.unit_price_cents)
      Line.new(kind: "recurring", description: item.description, amount_cents: item.unit_price_cents, ref: item.catalog_ref)
    end
    subtotal = lines.sum(&:amount_cents)

    discount_cents = 0
    if discount&.valid_on?(on)
      eligible = recurring.select { |i| discount.applies_to?(i) }.sum(&:unit_price_cents)
      discount_cents = discount.amount_for(eligible)
      lines << Line.new(kind: "discount", description: "Desconto #{discount.code}", amount_cents: -discount_cents, ref: [ "Discount", discount.id ]) if discount_cents.positive?
    end

    adjustment_total = adjustments.sum(&:amount_cents)
    adjustments.each do |adj|
      lines << Line.new(kind: "adjustment", description: adj.description, amount_cents: adj.amount_cents, ref: [ "SubscriptionAdjustment", adj.id ])
    end

    Breakdown.new(lines:, subtotal_cents: subtotal, discount_cents:, adjustments_cents: adjustment_total,
                  total_cents: subtotal - discount_cents + adjustment_total, currency: MoneyMath::CURRENCY)
  end

  # Proration of moving from old_items to new_items on `effective_on` inside
  # the current period [period_start, period_end). Returns signed adjustment
  # lines: a credit per removed/replaced item and a charge per added item, each
  # rounded half-up. Example: R$100 -> R$160 with 15 of 30 days left gives
  # -50.00 + 80.00 = +30.00.
  def proration(removed:, added:, effective_on:, period_start:, period_end:)
    total_days = (period_end - period_start).to_i
    remaining = (period_end - effective_on).to_i
    raise ArgumentError, "effective date outside current period" unless remaining.between?(1, total_days)

    credits = removed.filter_map do |item|
      amount = MoneyMath.prorate(item.unit_price_cents, remaining, total_days)
      next if amount.zero?

      { kind: "proration_credit", amount_cents: -amount,
        description: "Crédito proporcional: #{item.description} (#{remaining}/#{total_days} dias)" }
    end
    charges = added.filter_map do |item|
      amount = MoneyMath.prorate(item.unit_price_cents, remaining, total_days)
      next if amount.zero?

      { kind: "proration_charge", amount_cents: amount,
        description: "Cobrança proporcional: #{item.description} (#{remaining}/#{total_days} dias)" }
    end
    credits + charges
  end

  def validate_cents!(value)
    raise ArgumentError, "invalid cents: #{value.inspect}" unless MoneyMath.valid_cents?(value)
  end
end
