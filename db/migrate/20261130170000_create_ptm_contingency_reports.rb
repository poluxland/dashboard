class CreatePtmContingencyReports < ActiveRecord::Migration[8.1]
  def change
    create_table :ptm_contingency_reports do |t|
      t.date :occurred_on, null: false
      t.time :call_time
      t.time :arrival_time
      t.time :departure_time
      t.string :equipment, null: false
      t.string :area, null: false
      t.string :requester
      t.string :work_order
      t.string :team
      t.boolean :supervisor_contacted, null: false
      t.boolean :risk_assessment_done, null: false
      t.string :lockout, null: false
      t.string :special_permits
      t.text :symptoms, null: false
      t.text :probable_cause
      t.text :corrective_action
      t.string :failure_type, null: false
      t.boolean :equipment_stopped, null: false
      t.integer :downtime_minutes
      t.string :resolution, null: false
      t.boolean :returned_to_service, null: false
      t.text :final_condition
      t.text :materials
      t.text :follow_up
      t.string :follow_up_priority
      t.string :received_by
      t.string :created_by_email
      t.string :updated_by_email
      t.datetime :notice_sent_at
      t.timestamps

      t.index [ :occurred_on, :id ]
      t.index :id, where: "notice_sent_at IS NULL", name: "index_ptm_contingencies_pending_notice"
    end

    create_table :ptm_contingency_weekly_deliveries do |t|
      t.date :week_start, null: false
      t.datetime :sent_at
      t.timestamps
      t.index :week_start, unique: true
    end
  end
end
