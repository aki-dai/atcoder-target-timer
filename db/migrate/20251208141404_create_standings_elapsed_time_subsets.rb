class CreateStandingsElapsedTimeSubsets < ActiveRecord::Migration[8.1]
  def change
    create_table :standings_elapsed_time_subsets do |t|
      t.references :standing, null: false, foreign_key: true
      t.bigint :elapsed_time
      t.integer :subset

      t.timestamps
    end
  end
end
