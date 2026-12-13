class AddDifficultyToContestTasks < ActiveRecord::Migration[8.1]
  def change
    add_column :contest_tasks, :difficulty, :integer
  end
end
