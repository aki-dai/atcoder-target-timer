class AddSolvedToStandingsElapsedTimeSubsets < ActiveRecord::Migration[8.1]
  def change
    add_column :standings_elapsed_time_subsets, :solved, :boolean
  end
end
