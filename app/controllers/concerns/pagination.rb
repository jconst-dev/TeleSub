module Pagination
  MAX_PER_PAGE = 100
  DEFAULT_PER_PAGE = 25

  private

  def paginate(scope)
    page = [ params.fetch(:page, 1).to_i, 1 ].max
    per_page = params.fetch(:per_page, DEFAULT_PER_PAGE).to_i.clamp(1, MAX_PER_PAGE)
    total = scope.count
    records = scope.offset((page - 1) * per_page).limit(per_page)
    [ records, { page:, per_page:, total:, total_pages: (total.to_f / per_page).ceil } ]
  end

  def render_page(scope, serializer, **options)
    records, meta = paginate(scope)
    render json: { data: records.map { |r| serializer.call(r, **options) }, meta: }
  end

  def date_param(name)
    value = params[name]
    return nil if value.blank?

    Date.iso8601(value.to_s)
  rescue Date::Error
    raise DomainError.invalid("#{name} must be an ISO date (YYYY-MM-DD).", code: "invalid_date")
  end
end
