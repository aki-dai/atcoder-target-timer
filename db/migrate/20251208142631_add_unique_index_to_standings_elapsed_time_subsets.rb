class AddUniqueIndexToStandingsElapsedTimeSubsets < ActiveRecord::Migration[8.1]
  def change
    # standing_idとsubsetの順序を入れ替えてインデックスを作成
    # subset, standing_idの順にすることで、subsetのみでの検索もインデックスが効くようになる可能性がある
    add_index :standings_elapsed_time_subsets, [:subset, :standing_id], unique: true, name: 'index_standings_elapsed_time_subsets_on_subset_and_standing'
  end
end
