class CreateDomain < ActiveRecord::Migration[8.1]
  def change
    create_table :passkey_credentials do |t|
      t.references :user, null: false, foreign_key: true
      t.string :external_id, null: false # base64url credential id
      t.text :public_key, null: false
      t.bigint :sign_count, null: false, default: 0
      t.string :nickname, null: false
      t.datetime :last_used_at
      t.timestamps
    end
    add_index :passkey_credentials, :external_id, unique: true

    create_table :icons do |t|
      t.string :slug, null: false
      t.string :name, null: false
      t.text :summary
      t.text :history
      t.string :feast_days
      # Public contact for visit requests (never the guardian's travel details).
      t.string :public_contact
      t.boolean :published, null: false, default: false
      t.timestamps
    end
    add_index :icons, :slug, unique: true

    create_table :parishes do |t|
      t.string :name, null: false
      t.string :jurisdiction
      t.string :address
      t.string :city, null: false
      t.string :region
      t.string :country, null: false, default: "US"
      t.decimal :latitude, precision: 9, scale: 6
      t.decimal :longitude, precision: 9, scale: 6
      t.string :website
      t.timestamps
    end

    create_table :icon_stewardships do |t|
      t.references :user, null: false, foreign_key: true
      t.references :icon, null: false, foreign_key: true
      t.timestamps
    end
    add_index :icon_stewardships, [ :user_id, :icon_id ], unique: true

    create_table :parish_memberships do |t|
      t.references :user, null: false, foreign_key: true
      t.references :parish, null: false, foreign_key: true
      t.timestamps
    end
    add_index :parish_memberships, [ :user_id, :parish_id ], unique: true

    create_table :visits do |t|
      t.references :icon, null: false, foreign_key: true
      t.references :parish, null: false, foreign_key: true
      t.date :starts_on, null: false
      t.date :ends_on, null: false
      t.string :status, null: false, default: "tentative" # tentative/confirmed/cancelled
      t.text :schedule # services during the visit, plain text
      t.text :notes
      # Until this time the public sees only city/region and dates.
      t.datetime :details_public_at
      t.timestamps
    end
    add_index :visits, [ :icon_id, :starts_on ]

    create_table :testimonies do |t|
      t.references :icon, null: false, foreign_key: true
      t.references :visit, foreign_key: true
      t.text :body, null: false
      t.string :display_name # optional, shown publicly
      t.string :contact # optional, private, for moderators only
      t.boolean :consent_to_publish, null: false, default: false
      t.string :status, null: false, default: "pending" # pending/approved/rejected
      t.references :reviewed_by, foreign_key: { to_table: :users }
      t.datetime :reviewed_at
      t.timestamps
    end
    add_index :testimonies, [ :icon_id, :status ]

    create_table :invitations do |t|
      t.string :email_address, null: false
      t.string :name, null: false
      t.string :role, null: false, default: "priest"
      t.references :icon, foreign_key: true   # grants stewardship if set
      t.references :parish, foreign_key: true # grants membership if set
      t.references :invited_by, null: false, foreign_key: { to_table: :users }
      t.string :token_digest, null: false
      t.datetime :expires_at, null: false
      t.datetime :accepted_at
      t.timestamps
    end
    add_index :invitations, :token_digest, unique: true
  end
end
