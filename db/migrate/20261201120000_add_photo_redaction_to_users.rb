class AddPhotoRedactionToUsers < ActiveRecord::Migration[8.1]
  def change
    add_column :users, :photo_redaction, :integer, default: 0, null: false
  end
end
