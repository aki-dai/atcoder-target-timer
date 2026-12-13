class AddCompetitionCountToStandingsElapsedTimeSubsets < ActiveRecord::Migration[8.1]
  def change
    add_column :standings_elapsed_time_subsets, :competition_count, :integer
  end
end
