class DropStandingsElapsedTimeSubsets < ActiveRecord::Migration[8.1]
  def change
    drop_table :standings_elapsed_time_subsets
  end
end
