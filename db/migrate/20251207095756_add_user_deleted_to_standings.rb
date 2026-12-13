class AddUserDeletedToStandings < ActiveRecord::Migration[8.1]
  def change
    add_column :standings, :user_deleted, :boolean
  end
end
