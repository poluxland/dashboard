class AddSubmissionIdToEnvasadoraReports < ActiveRecord::Migration[8.1]
  def change
    add_column :envasadora_reports, :submission_id, :uuid
    add_index :envasadora_reports, [ :author_email, :submission_id ], unique: true
  end
end
