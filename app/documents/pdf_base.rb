require "prawn"
require "prawn/table"

# Shared layout for generated PDFs. Every page carries a visible
# demonstration notice; nothing here resembles a bank slip (no barcode, no
# "linha digitável", no bank data).
class PdfBase
  NOTICE = "DOCUMENTO DEMONSTRATIVO — SEM VALOR FISCAL OU DE COBRANÇA. Gerado pelo TeleSub (projeto de portfólio).".freeze

  def initialize
    @pdf = Prawn::Document.new(page_size: "A4", margin: 40, info: { Title: title, Creator: "TeleSub demo" })
    font_dir = "/usr/share/fonts/truetype/dejavu"
    if File.exist?("#{font_dir}/DejaVuSans.ttf")
      @pdf.font_families.update("DejaVu" => { normal: "#{font_dir}/DejaVuSans.ttf", bold: "#{font_dir}/DejaVuSans-Bold.ttf" })
      @pdf.font "DejaVu"
    end
  end

  def render
    header
    body
    footer
    @pdf.render
  end

  private

  def header
    @pdf.fill_color "B00020"
    @pdf.text "DEMONSTRAÇÃO", size: 10, style: :bold
    @pdf.fill_color "000000"
    @pdf.text "TeleSub", size: 20, style: :bold
    @pdf.text title, size: 14
    @pdf.move_down 12
  end

  def footer
    @pdf.repeat(:all) do
      @pdf.bounding_box([ 0, 20 ], width: @pdf.bounds.width, height: 20) { @pdf.text NOTICE, size: 7, color: "B00020" }
    end
  end

  def table(rows, **opts, &customize)
    @pdf.table(rows, header: true, width: @pdf.bounds.width, cell_style: { size: 9, padding: 4 }, **opts) do |t|
      t.row(0).font_style = :bold
      t.row(0).background_color = "EEEEEE"
      customize&.call(t)
    end
  end

  def brl(cents) = Formatting.brl(cents)
end
