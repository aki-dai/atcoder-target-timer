class AddRatedToStandings < ActiveRecord::Migration[8.1]
  def change
    add_column :standings, :rated, :boolean
  end
end
