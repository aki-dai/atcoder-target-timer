class CreateContestTasks < ActiveRecord::Migration[8.1]
  def change
    create_table :contest_tasks do |t|
      t.string :contest_screen_name
      t.string :assignment, limit: 8
      t.string :task_name
      t.string :task_screen_name

      t.timestamps
    end
  end
end
