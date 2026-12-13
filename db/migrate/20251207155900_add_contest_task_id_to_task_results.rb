class AddContestTaskIdToTaskResults < ActiveRecord::Migration[8.1]
  def change
    add_reference :task_results, :contest_task, null: false, foreign_key: true
  end
end
