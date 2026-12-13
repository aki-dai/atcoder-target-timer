class CreateTaskResults < ActiveRecord::Migration[8.1]
  def change
    create_table :task_results do |t|
      t.string :task_screen_name
      t.references :standing, null: false, foreign_key: true
      t.integer :submission_count
      t.integer :accepted
      t.integer :penalty
      t.integer :score
      t.bigint :elapsed
      t.bigint :submission_id

      t.timestamps
    end
  end
end
