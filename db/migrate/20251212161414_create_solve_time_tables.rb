class CreateSolveTimeTables < ActiveRecord::Migration[8.1]
  def change
    create_table :standings_solve_times do |t|
      t.references :contest_task, null: false, foreign_key: true
      t.references :standing, null: false, foreign_key: true
      t.integer :rating_at_that_time
      t.integer :competition_count
      t.boolean :solved
      t.integer :solve_time

      t.timestamps
    end

    add_index :standings_solve_times, [:contest_task_id, :standing_id], unique: true

    create_table :standing_solve_time_median_bins do |t|
      t.references :contest_task, null: false, foreign_key: true
      t.integer :least_rating
      t.integer :solve_time_median
      t.integer :weight

      t.timestamps
    end
  end
end
