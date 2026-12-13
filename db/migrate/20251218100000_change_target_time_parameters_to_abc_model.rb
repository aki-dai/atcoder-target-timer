class ChangeTargetTimeParametersToAbcModel < ActiveRecord::Migration[8.1]
  def change
    # 旧: ts, a, k
    # 新: a(A), b(B), c(C), k
    #
    # ts は定数項として c に名称変更し、b を追加する
    if column_exists?(:target_time_parameters, :ts) && !column_exists?(:target_time_parameters, :c)
      rename_column :target_time_parameters, :ts, :c
    end

    add_column :target_time_parameters, :b, :float unless column_exists?(:target_time_parameters, :b)
  end
end



