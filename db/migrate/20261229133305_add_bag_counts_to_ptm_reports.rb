class AddBagCountsToPtmReports < ActiveRecord::Migration[8.1]
  def change
    add_column :ptm_reports, :broken_bags, :integer
    add_column :ptm_reports, :discarded_bags, :integer
    add_column :ptm_reports, :unrecognized_bags, :integer
  end
end
