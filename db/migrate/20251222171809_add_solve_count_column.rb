class AddSolveCountColumn < ActiveRecord::Migration[8.1]
  def change
    add_column :standing_solve_time_median_bins, :solve_count, :integer
    add_column :standing_solve_time_median_bins, :all_count, :integer
  end
end
