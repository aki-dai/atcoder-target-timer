class AddCompetitionCountToStandings < ActiveRecord::Migration[8.1]
  def change
    add_column :standings, :competition_count, :integer
  end
end
