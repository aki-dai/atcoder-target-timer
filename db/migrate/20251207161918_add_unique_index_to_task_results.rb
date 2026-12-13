class AddUniqueIndexToTaskResults < ActiveRecord::Migration[8.1]
  def change
    # 既存のカラムに対するインデックス追加なのでadd_columnは削除し、add_indexのみを行う
    # standing_idとcontest_task_idの複合ユニークインデックスを追加
    add_index :task_results, [:standing_id, :contest_task_id], unique: true
  end
end
