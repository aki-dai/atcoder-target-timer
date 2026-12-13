class AddRatingToStandingsElapsedTimeSubsets < ActiveRecord::Migration[8.1]
  def change
    add_column :standings_elapsed_time_subsets, :rating, :integer
  end
end
