# Price quote for a prospective contract. Returns the per-line breakdown,
# redundant extras and a catalog fingerprint. Contracting with a quote's
# fingerprint fails with 409 if the catalog changed in between.
class QuoteService
  VALIDITY = 30.minutes

  Result = Struct.new(:selection, :discount, :breakdown, :valid_until, keyword_init: true) do
    def fingerprint = selection.fingerprint
  end

  def self.call(plan_id:, pack_id:, extra_ids:, discount_code: nil, on: Clock.today)
    selection = CatalogSelection.resolve(plan_id:, pack_id:, extra_ids:, on:)
    discount = resolve_discount(discount_code, on)
    breakdown = Pricing.breakdown(recurring: selection.lines, discount:, on:)
    Result.new(selection:, discount:, breakdown:, valid_until: Clock.now + VALIDITY)
  end

  def self.resolve_discount(code, on)
    return nil if code.blank?

    discount = Discount.where("lower(code) = ?", code.to_s.strip.downcase).first
    raise DomainError.invalid("Unknown discount code.", code: "unknown_discount") unless discount
    raise DomainError.invalid("Discount is not valid on #{on}.", code: "discount_not_valid") unless discount.valid_on?(on)

    discount
  end
end
