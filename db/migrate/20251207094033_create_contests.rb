class CreateContests < ActiveRecord::Migration[8.1]
  def change
    create_table :contests do |t|
      t.string :contest_name
      t.string :contest_screen_name

      t.timestamps
    end
  end
end
