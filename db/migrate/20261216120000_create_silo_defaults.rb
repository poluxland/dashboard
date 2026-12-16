class CreateSiloDefaults < ActiveRecord::Migration[8.1]
  def change
    create_table :silo_defaults do |t|
      t.jsonb :cements, null: false
      t.timestamps
    end
  end
end
