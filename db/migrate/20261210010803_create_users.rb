class CreateUsers < ActiveRecord::Migration[8.1]
  def change
    create_table :users do |t|
      t.string :email_address, null: false
      t.string :name, null: false
      # Honorific shown in the UI, e.g. "Fr.", "Bishop", "Reader".
      t.string :title

      # Global role. Per-icon and per-parish authority lives in
      # icon_stewardships and parish_memberships.
      t.string :role, null: false, default: "priest"

      # Fallback login (password + TOTP). Null until the user sets one up.
      t.string :password_digest
      t.string :otp_secret # encrypted via Active Record Encryption
      t.datetime :otp_enabled_at
      t.datetime :otp_last_used_at

      # WebAuthn user handle (random, stable, not the database id).
      t.string :webauthn_id, null: false

      # Admin-granted exception letting a privileged user (admin/guardian)
      # use the password+TOTP fallback instead of a mandatory passkey.
      t.boolean :auth_exception, null: false, default: false
      t.text :auth_exception_reason
      t.references :auth_exception_granted_by, foreign_key: { to_table: :users }

      t.references :invited_by, foreign_key: { to_table: :users }
      t.datetime :disabled_at

      t.timestamps
    end
    add_index :users, :email_address, unique: true
    add_index :users, :webauthn_id, unique: true
  end
end
