# Resolves a requested contract (one plan XOR one pack, plus extras) against
# the catalog versions in effect on a date. Unknown, archived or unpriced
# items are rejected explicitly. Repeated extras are collapsed; extras already
# included in the chosen pack are dropped from charging and reported as
# redundant (the original system's "never charge twice" rule).
class CatalogSelection
  MAX_EXTRAS = 30

  Line = Struct.new(:kind, :item, :price_version, :pack_version, :description, :unit_price_cents, :included_services, keyword_init: true) do
    def catalog_ref = [ item.class.name, item.id ]
  end

  attr_reader :on, :base_line, :extra_lines, :redundant_extras, :duplicate_extra_ids

  def self.resolve(plan_id:, pack_id:, extra_ids:, on:) = new(plan_id:, pack_id:, extra_ids:, on:).tap(&:resolve!)

  def initialize(plan_id:, pack_id:, extra_ids:, on:)
    @plan_id = plan_id.presence
    @pack_id = pack_id.presence
    @raw_extra_ids = Array(extra_ids)
    @on = on
  end

  def lines = [ base_line, *extra_lines ]

  def recurring_cents = lines.sum(&:unit_price_cents)

  # Identifies the exact catalog versions used. A quote is only honored at
  # contract time if the fingerprint still matches.
  def fingerprint
    parts = lines.map { |l| [ l.kind, l.item.id, l.price_version.id, l.pack_version&.id ] }
    OpenSSL::Digest::SHA256.hexdigest(parts.to_json)[0, 32]
  end

  def resolve!
    validate_base_choice!
    extra_ids = normalize_extra_ids!
    @base_line = @pack_id ? pack_line : plan_line
    included = @base_line.included_services.map { |s| s[:id] }
    @redundant_extras = []
    @extra_lines = []
    services = AdditionalService.where(id: extra_ids).lock(share_lock).includes(:price_versions).index_by(&:id)
    unknown = extra_ids - services.keys
    raise DomainError.invalid("Unknown additional services: #{unknown.join(', ')}", code: "unknown_extras", details: { ids: unknown }) if unknown.any?

    extra_ids.each do |id|
      service = services.fetch(id)
      if included.include?(id)
        @redundant_extras << { id:, name: service.name }
        next
      end
      @extra_lines << build_line("extra", service)
    end
    self
  end

  private

  # Inside a transaction, catalog rows are share-locked so a concurrent
  # archive or price publication (which take FOR UPDATE) waits for us.
  def share_lock = ActiveRecord::Base.connection.transaction_open? ? "FOR SHARE" : false

  def validate_base_choice!
    return if [ @plan_id, @pack_id ].compact.size == 1

    raise DomainError.invalid("Choose exactly one plan or one pack.", code: "plan_xor_pack")
  end

  def normalize_extra_ids!
    ids = @raw_extra_ids.map { |raw| Integer(raw.to_s, 10) }
    raise DomainError.invalid("At most #{MAX_EXTRAS} extras.", code: "too_many_extras") if ids.size > MAX_EXTRAS

    @duplicate_extra_ids = ids.tally.select { |_, n| n > 1 }.keys
    ids.uniq
  rescue ArgumentError, TypeError
    raise DomainError.invalid("Extra service ids must be integers.", code: "invalid_extras")
  end

  def plan_line
    plan = SubscriptionPlan.lock(share_lock).find_by(id: @plan_id) or raise DomainError.invalid("Unknown plan.", code: "unknown_plan")
    build_line("plan", plan)
  end

  def pack_line
    pack = Pack.lock(share_lock).find_by(id: @pack_id) or raise DomainError.invalid("Unknown pack.", code: "unknown_pack")
    pack_version = pack.pack_version_on(on) or raise DomainError.invalid("Pack has no composition in effect.", code: "unavailable_item")
    services = pack_version.additional_services.map { |s| { id: s.id, name: s.name } }
    build_line("pack", pack, pack_version:, included_services: services)
  end

  def build_line(kind, item, pack_version: nil, included_services: [])
    unless item.active?
      raise DomainError.invalid("#{item.name} is archived and cannot be contracted.", code: "unavailable_item",
                                details: { type: item.class.name, id: item.id })
    end
    version = item.price_version_on(on)
    unless version
      raise DomainError.invalid("#{item.name} has no price in effect.", code: "unavailable_item",
                                details: { type: item.class.name, id: item.id })
    end

    Line.new(kind:, item:, price_version: version, pack_version:, description: item.name,
             unit_price_cents: version.amount_cents, included_services:)
  end
end
