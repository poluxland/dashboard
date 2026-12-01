class AddStopTypeToPtmEvents < ActiveRecord::Migration[8.1]
  def change
    add_column :ptm_events, :stop_type, :string
  end
end
