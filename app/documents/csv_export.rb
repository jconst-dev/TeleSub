require "csv"

# CSV export with formula-injection protection: any cell starting with
# = + - @ tab or CR is prefixed with an apostrophe so spreadsheet apps treat
# it as text.
module CsvExport
  MAX_ROWS = 50_000
  DANGEROUS = /\A[=+\-@\t\r]/

  module_function

  def generate(headers, rows)
    CSV.generate(col_sep: ";") do |csv|
      csv << headers
      rows.each { |row| csv << row.map { |cell| safe(cell) } }
    end
  end

  def safe(cell)
    text = cell.to_s
    text.match?(DANGEROUS) ? "'#{text}" : text
  end
end
