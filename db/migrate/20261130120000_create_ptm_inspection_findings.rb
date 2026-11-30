class CreatePtmInspectionFindings < ActiveRecord::Migration[8.1]
  def change
    create_table :ptm_inspection_findings do |t|
      t.date :inspection_date, null: false
      t.string :equipment_tag, null: false
      t.string :area, null: false
      t.text :description, null: false
      t.text :corrective_action
      t.string :failure_type, null: false
      t.string :priority, null: false
      t.string :status, default: "Pendiente", null: false
      t.string :created_by_email
      t.string :updated_by_email
      t.timestamps

      t.index [ :inspection_date, :id ]
    end
  end
end
