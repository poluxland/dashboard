require "test_helper"

class OperatorChecklistMailerTest < ActionMailer::TestCase
  setup do
    @zone = Time.find_zone!("America/Santiago")
    @asset = MobileAsset.create!(code: "HQ01")
    @other_asset = MobileAsset.create!(code: "HQ02")
  end

  test "La Calera reports the latest checklist per asset in the preceding eight hours" do
    cutoff = @zone.local(2026, 11, 19, 6)
    checklist(@asset, cutoff - 8.hours, comments: "Reemplazado dentro del turno")
    checklist(@asset, cutoff - 1.minute, hour_meter: 313, operator: "María Soto", comments: "Comentario & foto",
              c3: "Si", c4: "No(grave)", c8: "No(leve)", c10: "Si")
    checklist(@asset, cutoff, comments: "Pertenece al turno siguiente")
    checklist(@other_asset, cutoff - 8.hours - 1.second, comments: "Fuera del turno anterior")
    checklist(@other_asset, cutoff - 8.hours, comments: "Inicio del turno", c1: "No(grave)")
    checklist(@other_asset, cutoff - 1.minute, plant: "PTM", comments: "Otra planta")

    email = OperatorChecklistMailer.report(plant: "LCA", scheduled_at: cutoff)
    html = Nokogiri::HTML(email.html_part.decoded)

    assert_equal %w[
      alejandro.olivares@msindustrial.cl
      claudio.tapia@msindustrial.cl
      claudio.villanueva@msindustrial.cl
      diego.castillo@msindustrial.cl
      fernando.gonzalez@msindustrial.cl
      hernan.martinez@msindustrial.cl
      hernan.martinezg@msindustrial.cl
      jose.jerez@msindustrial.cl
      marcos.prospero@msindustrial.cl
      marisela.alvarado@msindustrial.cl
      maryorie.fajardo@msindustrial.cl
      simon.rojas@msindustrial.cl
      supervisor.envasadora@msindustrial.cl
    ], email.to.sort
    table = html.at_css("table[aria-labelledby='checklist-report']")
    assert_equal [ "Equipo y operador", "Puntaje", "Hallazgos y comentarios" ], table.css("thead th").map { |cell| cell.text.strip }
    first, second = table.css("tbody tr")
    assert_equal [ "HQ01", "HQ02" ], [ first, second ].map { |row| row.at_css("th strong").text }
    assert_includes first.at_css("th").text, "19/11/2026 05:59Horómetro 313María Soto"
    assert_includes second.at_css("th").text, "18/11/2026 22:00Horómetro 100Operador de prueba"
    assert_equal [ "62,5 %", "0 %" ], [ first, second ].map { |row| row.at_css("td").text }
    assert_equal "Graves (1) · FrenosLeves (1) · NeumáticosComentarios · Comentario & foto", first.css("td").last.text
    assert_equal "Graves (1) · FugasLeves (0) · —Comentarios · Inicio del turno", second.css("td").last.text
    logo = email.attachments["impromaq-logo.png"]
    assert logo.inline?
    assert_equal logo.url, html.at_css("img[alt='Logo Impromaq']")["src"]
    assert_includes email.text_part.decoded, "H 313 · Operador María Soto · % 62,5\n"
    assert_includes email.text_part.decoded, "Graves (1): Frenos"
  end

  test "Puerto Montt preserves every checklist from the previous Chilean day" do
    cutoff = Time.utc(2026, 11, 19, 12)
    checklist(@asset, @zone.local(2026, 11, 18), plant: "PTM", comments: "Primero")
    checklist(@asset, @zone.local(2026, 11, 18, 23, 59), plant: "PTM", comments: "Último")
    checklist(@asset, @zone.local(2026, 11, 19), plant: "PTM", comments: "Día siguiente")

    email = OperatorChecklistMailer.report(plant: "PTM", scheduled_at: cutoff)
    html = Nokogiri::HTML(email.html_part.decoded)

    assert_equal 11, email.to.size
    assert_includes email.to, "hernan.martinezg@msindustrial.cl"
    assert_includes email.to, "julio.alvear@msindustrial.cl"
    assert_equal "Checklist de operador · Puerto Montt · 18/11/2026", email.subject
    rows = html.css("table[aria-labelledby='checklist-report'] tbody tr")
    assert_equal [ "Comentarios · Último", "Comentarios · Primero" ], rows.map { |row| row.css("td").last.children.last.text }
    assert_equal "—", rows.first.at_css("td").text
  end

  private

  def checklist(asset, created_at, plant: "LCA", **values)
    answers = EquipmentChecklist::QUESTIONS.keys.index_with("No aplica")
    EquipmentChecklist.create!(answers.merge(mobile_asset: asset, operator: "Operador de prueba", hour_meter: 100,
                                              c17: plant, created_at: created_at).merge(values))
  end
end
