class CreateAtcoderCookieTokens < ActiveRecord::Migration[8.1]
  def change
    create_table :atcoder_cookie_tokens do |t|
      t.text :cookie_header

      t.timestamps
    end
    add_index :atcoder_cookie_tokens, :updated_at
  end
end
