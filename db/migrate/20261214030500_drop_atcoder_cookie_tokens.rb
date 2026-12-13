class DropAtcoderCookieTokens < ActiveRecord::Migration[8.1]
  def change
    drop_table :atcoder_cookie_tokens do |t|
      t.text :cookie_header
      t.timestamps
      t.index :updated_at
    end
  end
end
