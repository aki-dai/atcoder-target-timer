class CreateStandings < ActiveRecord::Migration[8.1]
  def change
    create_table :standings do |t|
      t.references :contest, null: false, foreign_key: true
      t.integer :rank
      t.string :user_name
      t.integer :rating_at_that_time
      t.integer :submission_count
      t.integer :accepted
      t.integer :penalty
      t.integer :score
      t.bigint :elapsed

      t.timestamps
    end
  end
end
