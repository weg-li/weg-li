# frozen_string_literal: true

class CreatePasskeys < ActiveRecord::Migration[8.1]
  def change
    add_column :users, :webauthn_user_handle, :string

    create_table :passkeys do |t|
      t.references :user, null: false, foreign_key: true
      t.string :credential_id, null: false
      t.text :public_key, null: false
      t.bigint :sign_count, null: false, default: 0
      t.string :name, null: false

      t.timestamps
    end
    add_index :passkeys, :credential_id, unique: true
    add_index :users, :webauthn_user_handle, unique: true
  end
end
