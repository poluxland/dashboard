class AllowPtmInspectionsWithoutFindings < ActiveRecord::Migration[8.1]
  def up
    add_column :ptm_inspection_findings, :finding_detected, :boolean, default: true, null: false
    %i[description failure_type priority status].each do |column|
      change_column_null :ptm_inspection_findings, column, true
    end
  end

  def down
    if select_value("SELECT 1 FROM ptm_inspection_findings WHERE finding_detected = FALSE LIMIT 1")
      raise ActiveRecord::IrreversibleMigration, "Hay inspecciones sin hallazgos registradas."
    end

    %i[description failure_type priority status].each do |column|
      change_column_null :ptm_inspection_findings, column, false
    end
    remove_column :ptm_inspection_findings, :finding_detected
  end
end
