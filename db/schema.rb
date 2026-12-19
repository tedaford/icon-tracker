# This file is auto-generated from the current state of the database. Instead
# of editing this file, please use the migrations feature of Active Record to
# incrementally modify your database, and then regenerate this schema definition.
#
# This file is the source Rails uses to define your schema when running `bin/rails
# db:schema:load`. When creating a new database, `bin/rails db:schema:load` tends to
# be faster and is potentially less error prone than running all of your
# migrations from scratch. Old migrations may fail to apply correctly if those
# migrations use external dependencies or application code.
#
# It's strongly recommended that you check this file into your version control system.

ActiveRecord::Schema[8.1].define(version: 2026_12_19_020000) do
  create_table "active_storage_attachments", force: :cascade do |t|
    t.string "name", null: false
    t.string "record_type", null: false
    t.bigint "record_id", null: false
    t.bigint "blob_id", null: false
    t.datetime "created_at", null: false
    t.index ["blob_id"], name: "index_active_storage_attachments_on_blob_id"
    t.index ["record_type", "record_id", "name", "blob_id"], name: "index_active_storage_attachments_uniqueness", unique: true
  end

  create_table "active_storage_blobs", force: :cascade do |t|
    t.string "key", null: false
    t.string "filename", null: false
    t.string "content_type"
    t.text "metadata"
    t.string "service_name", null: false
    t.bigint "byte_size", null: false
    t.string "checksum"
    t.datetime "created_at", null: false
    t.index ["key"], name: "index_active_storage_blobs_on_key", unique: true
  end

  create_table "active_storage_variant_records", force: :cascade do |t|
    t.bigint "blob_id", null: false
    t.string "variation_digest", null: false
    t.index ["blob_id", "variation_digest"], name: "index_active_storage_variant_records_uniqueness", unique: true
  end

  create_table "icon_stewardships", force: :cascade do |t|
    t.integer "user_id", null: false
    t.integer "icon_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["icon_id"], name: "index_icon_stewardships_on_icon_id"
    t.index ["user_id", "icon_id"], name: "index_icon_stewardships_on_user_id_and_icon_id", unique: true
    t.index ["user_id"], name: "index_icon_stewardships_on_user_id"
  end

  create_table "icons", force: :cascade do |t|
    t.string "slug", null: false
    t.string "name", null: false
    t.text "summary"
    t.text "history"
    t.string "feast_days"
    t.string "public_contact"
    t.boolean "published", default: false, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "name_ru"
    t.text "summary_ru"
    t.text "history_ru"
    t.string "feast_days_ru"
    t.index ["slug"], name: "index_icons_on_slug", unique: true
  end

  create_table "invitations", force: :cascade do |t|
    t.string "email_address", null: false
    t.string "name", null: false
    t.string "role", default: "priest", null: false
    t.integer "icon_id"
    t.integer "parish_id"
    t.integer "invited_by_id", null: false
    t.string "token_digest", null: false
    t.datetime "expires_at", null: false
    t.datetime "accepted_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "locale", default: "en", null: false
    t.index ["icon_id"], name: "index_invitations_on_icon_id"
    t.index ["invited_by_id"], name: "index_invitations_on_invited_by_id"
    t.index ["parish_id"], name: "index_invitations_on_parish_id"
    t.index ["token_digest"], name: "index_invitations_on_token_digest", unique: true
  end

  create_table "parish_memberships", force: :cascade do |t|
    t.integer "user_id", null: false
    t.integer "parish_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["parish_id"], name: "index_parish_memberships_on_parish_id"
    t.index ["user_id", "parish_id"], name: "index_parish_memberships_on_user_id_and_parish_id", unique: true
    t.index ["user_id"], name: "index_parish_memberships_on_user_id"
  end

  create_table "parishes", force: :cascade do |t|
    t.string "name", null: false
    t.string "jurisdiction"
    t.string "address"
    t.string "city", null: false
    t.string "region"
    t.string "country", default: "US", null: false
    t.decimal "latitude", precision: 9, scale: 6
    t.decimal "longitude", precision: 9, scale: 6
    t.string "website"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.decimal "city_latitude", precision: 9, scale: 6
    t.decimal "city_longitude", precision: 9, scale: 6
    t.boolean "location_manual", default: false, null: false
    t.boolean "city_location_manual", default: false, null: false
    t.string "geocoding_status"
    t.string "geocoding_message"
    t.string "geocoded_query"
    t.datetime "geocoded_at"
  end

  create_table "passkey_credentials", force: :cascade do |t|
    t.integer "user_id", null: false
    t.string "external_id", null: false
    t.text "public_key", null: false
    t.bigint "sign_count", default: 0, null: false
    t.string "nickname", null: false
    t.datetime "last_used_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["external_id"], name: "index_passkey_credentials_on_external_id", unique: true
    t.index ["user_id"], name: "index_passkey_credentials_on_user_id"
  end

  create_table "sessions", force: :cascade do |t|
    t.integer "user_id", null: false
    t.string "ip_address"
    t.string "user_agent"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["user_id"], name: "index_sessions_on_user_id"
  end

  create_table "site_settings", force: :cascade do |t|
    t.boolean "geocoding_enabled", default: true, null: false
    t.text "geocoding_disabled_reason"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
  end

  create_table "testimonies", force: :cascade do |t|
    t.integer "icon_id", null: false
    t.integer "visit_id"
    t.text "body", null: false
    t.string "display_name"
    t.string "contact"
    t.boolean "consent_to_publish", default: false, null: false
    t.string "status", default: "pending", null: false
    t.integer "reviewed_by_id"
    t.datetime "reviewed_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["icon_id", "status"], name: "index_testimonies_on_icon_id_and_status"
    t.index ["icon_id"], name: "index_testimonies_on_icon_id"
    t.index ["reviewed_by_id"], name: "index_testimonies_on_reviewed_by_id"
    t.index ["visit_id"], name: "index_testimonies_on_visit_id"
  end

  create_table "users", force: :cascade do |t|
    t.string "email_address", null: false
    t.string "name", null: false
    t.string "title"
    t.string "role", default: "priest", null: false
    t.string "password_digest"
    t.string "otp_secret"
    t.datetime "otp_enabled_at"
    t.datetime "otp_last_used_at"
    t.string "webauthn_id", null: false
    t.boolean "auth_exception", default: false, null: false
    t.text "auth_exception_reason"
    t.integer "auth_exception_granted_by_id"
    t.integer "invited_by_id"
    t.datetime "disabled_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["auth_exception_granted_by_id"], name: "index_users_on_auth_exception_granted_by_id"
    t.index ["email_address"], name: "index_users_on_email_address", unique: true
    t.index ["invited_by_id"], name: "index_users_on_invited_by_id"
    t.index ["webauthn_id"], name: "index_users_on_webauthn_id", unique: true
  end

  create_table "versions", force: :cascade do |t|
    t.string "whodunnit"
    t.datetime "created_at"
    t.bigint "item_id", null: false
    t.string "item_type", null: false
    t.string "event", null: false
    t.text "object", limit: 1073741823
    t.text "object_changes", limit: 1073741823
    t.index ["item_type", "item_id"], name: "index_versions_on_item_type_and_item_id"
  end

  create_table "visits", force: :cascade do |t|
    t.integer "icon_id", null: false
    t.integer "parish_id", null: false
    t.date "starts_on", null: false
    t.date "ends_on", null: false
    t.string "status", default: "tentative", null: false
    t.text "schedule"
    t.text "notes"
    t.datetime "details_public_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["icon_id", "starts_on"], name: "index_visits_on_icon_id_and_starts_on"
    t.index ["icon_id"], name: "index_visits_on_icon_id"
    t.index ["parish_id"], name: "index_visits_on_parish_id"
  end

  add_foreign_key "active_storage_attachments", "active_storage_blobs", column: "blob_id"
  add_foreign_key "active_storage_variant_records", "active_storage_blobs", column: "blob_id"
  add_foreign_key "icon_stewardships", "icons"
  add_foreign_key "icon_stewardships", "users"
  add_foreign_key "invitations", "icons"
  add_foreign_key "invitations", "parishes"
  add_foreign_key "invitations", "users", column: "invited_by_id"
  add_foreign_key "parish_memberships", "parishes"
  add_foreign_key "parish_memberships", "users"
  add_foreign_key "passkey_credentials", "users"
  add_foreign_key "sessions", "users"
  add_foreign_key "testimonies", "icons"
  add_foreign_key "testimonies", "users", column: "reviewed_by_id"
  add_foreign_key "testimonies", "visits"
  add_foreign_key "users", "users", column: "auth_exception_granted_by_id"
  add_foreign_key "users", "users", column: "invited_by_id"
  add_foreign_key "visits", "icons"
  add_foreign_key "visits", "parishes"
end
