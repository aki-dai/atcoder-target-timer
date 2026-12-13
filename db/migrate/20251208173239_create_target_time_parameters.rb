class CreateTargetTimeParameters < ActiveRecord::Migration[8.1]
  def change
    create_table :target_time_parameters do |t|
      t.references :contest_task, null: false, foreign_key: true
      t.float :ts
      t.float :a
      t.float :k

      t.timestamps
    end
  end
end
