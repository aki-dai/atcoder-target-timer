class AddContestIdToContestTasks < ActiveRecord::Migration[8.1]
  def change
    add_reference :contest_tasks, :contest, null: false, foreign_key: true
  end
end
