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

ActiveRecord::Schema[8.1].define(version: 2026_12_30_023340) do
  create_table "accuracy_samples", force: :cascade do |t|
    t.integer "email_account_id", null: false
    t.integer "email_message_id", null: false
    t.text "predicted_labels", default: "[]", null: false
    t.float "confidence"
    t.string "model_id"
    t.string "stratum", default: "unlabeled", null: false
    t.datetime "sampled_at", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["email_account_id"], name: "index_accuracy_samples_on_email_account_id"
    t.index ["email_message_id"], name: "index_accuracy_samples_on_email_message_id", unique: true
  end

  create_table "analyze_chats", force: :cascade do |t|
    t.integer "email_account_id", null: false
    t.string "thread_id", null: false
    t.string "opportunity_key", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["email_account_id", "thread_id"], name: "index_analyze_chats_on_email_account_id_and_thread_id", unique: true
    t.index ["email_account_id"], name: "index_analyze_chats_on_email_account_id"
    t.index ["opportunity_key"], name: "index_analyze_chats_on_opportunity_key"
  end

  create_table "analyze_messages", force: :cascade do |t|
    t.integer "analyze_chat_id", null: false
    t.string "role", null: false
    t.text "content", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["analyze_chat_id", "created_at"], name: "index_analyze_messages_on_analyze_chat_id_and_created_at"
    t.index ["analyze_chat_id"], name: "index_analyze_messages_on_analyze_chat_id"
  end

  create_table "category_label_mappings", force: :cascade do |t|
    t.integer "email_account_id", null: false
    t.string "internal_category", null: false
    t.string "gmail_label_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["email_account_id", "internal_category"], name: "idx_on_email_account_id_internal_category_1fe1f9c491", unique: true
    t.index ["email_account_id"], name: "index_category_label_mappings_on_email_account_id"
  end

  create_table "corrections", force: :cascade do |t|
    t.integer "email_account_id", null: false
    t.integer "email_message_id", null: false
    t.text "from_labels", default: "[]", null: false
    t.text "to_labels", default: "[]", null: false
    t.string "source", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["email_account_id"], name: "index_corrections_on_email_account_id"
    t.index ["email_message_id", "created_at"], name: "index_corrections_on_email_message_id_and_created_at"
    t.index ["email_message_id"], name: "index_corrections_on_email_message_id"
  end

  create_table "digest_deliveries", force: :cascade do |t|
    t.integer "email_account_id", null: false
    t.string "period", default: "daily", null: false
    t.datetime "generated_at", null: false
    t.integer "item_count", default: 0, null: false
    t.string "status", default: "ready", null: false
    t.text "item_ids"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["email_account_id", "generated_at"], name: "index_digest_deliveries_on_email_account_id_and_generated_at"
    t.index ["email_account_id"], name: "index_digest_deliveries_on_email_account_id"
  end

  create_table "email_accounts", force: :cascade do |t|
    t.string "name"
    t.string "email"
    t.string "provider"
    t.boolean "active"
    t.text "taxonomy"
    t.text "settings"
    t.string "access_token"
    t.string "refresh_token"
    t.datetime "token_expires_at"
    t.string "client_id"
    t.string "client_secret"
    t.string "sync_cursor"
    t.datetime "last_synced_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "last_sync_status"
    t.text "last_sync_error"
    t.datetime "sync_started_at"
    t.datetime "sync_failure_notified_at"
  end

  create_table "email_messages", force: :cascade do |t|
    t.integer "email_account_id", null: false
    t.string "remote_id"
    t.string "thread_id"
    t.string "sender"
    t.string "recipient"
    t.string "subject"
    t.text "snippet"
    t.text "body_plain"
    t.text "body_html"
    t.datetime "received_at"
    t.text "raw_headers"
    t.text "remote_labels"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["email_account_id", "remote_id"], name: "index_email_messages_on_email_account_id_and_remote_id", unique: true
    t.index ["email_account_id"], name: "index_email_messages_on_email_account_id"
    t.index ["thread_id"], name: "index_email_messages_on_thread_id"
  end

  create_table "gmail_backfills", force: :cascade do |t|
    t.integer "email_account_id", null: false
    t.date "start_on", null: false
    t.date "end_on"
    t.string "status", default: "queued", null: false
    t.string "page_token"
    t.integer "fetched_count", default: 0, null: false
    t.integer "new_count", default: 0, null: false
    t.integer "skipped_count", default: 0, null: false
    t.integer "error_count", default: 0, null: false
    t.integer "triaged_count", default: 0, null: false
    t.text "last_error"
    t.datetime "started_at"
    t.datetime "finished_at"
    t.datetime "failure_notified_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["created_at"], name: "index_gmail_backfills_on_created_at"
    t.index ["email_account_id", "status"], name: "index_gmail_backfills_on_email_account_id_and_status"
    t.index ["email_account_id"], name: "index_gmail_backfills_on_email_account_id"
  end

  create_table "gmail_labels", force: :cascade do |t|
    t.integer "email_account_id", null: false
    t.string "gmail_label_id", null: false
    t.string "name", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["email_account_id", "gmail_label_id"], name: "index_gmail_labels_on_email_account_id_and_gmail_label_id", unique: true
    t.index ["email_account_id"], name: "index_gmail_labels_on_email_account_id"
  end

  create_table "sender_rules", force: :cascade do |t|
    t.integer "email_account_id", null: false
    t.string "pattern", null: false
    t.string "match_type", default: "email", null: false
    t.string "destination", null: false
    t.string "source", default: "manual", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "target_label"
    t.index ["email_account_id", "pattern"], name: "index_sender_rules_on_email_account_id_and_pattern", unique: true
    t.index ["email_account_id"], name: "index_sender_rules_on_email_account_id"
  end

  create_table "sender_stats", force: :cascade do |t|
    t.integer "email_account_id", null: false
    t.string "address", null: false
    t.integer "seen_count", default: 0, null: false
    t.integer "focus_count", default: 0, null: false
    t.datetime "last_seen_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["email_account_id", "address"], name: "index_sender_stats_on_email_account_id_and_address", unique: true
    t.index ["email_account_id"], name: "index_sender_stats_on_email_account_id"
  end

  create_table "triage_records", force: :cascade do |t|
    t.integer "email_message_id", null: false
    t.integer "email_account_id", null: false
    t.string "category"
    t.string "urgency"
    t.float "confidence"
    t.boolean "action_required"
    t.text "summary"
    t.text "suggested_labels"
    t.text "applied_labels"
    t.text "risk_indicators"
    t.text "action_items"
    t.string "status"
    t.string "model_id"
    t.datetime "reviewed_at"
    t.text "user_feedback"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "destination"
    t.boolean "left_inbox", default: false, null: false
    t.integer "rank_score"
    t.text "reasons"
    t.string "enrichment_model_id"
    t.string "queue_state", default: "open", null: false
    t.datetime "resolved_at"
    t.datetime "snoozed_until"
    t.string "classification_version", default: "v2", null: false
    t.string "confidence_band"
    t.text "classifier_labels"
    t.datetime "classified_at"
    t.boolean "classify_pending", default: false, null: false
    t.index ["category"], name: "index_triage_records_on_category"
    t.index ["classify_pending"], name: "index_triage_records_on_classify_pending"
    t.index ["confidence_band"], name: "index_triage_records_on_confidence_band"
    t.index ["email_account_id"], name: "index_triage_records_on_email_account_id"
    t.index ["email_message_id"], name: "index_triage_records_on_email_message_id", unique: true
    t.index ["queue_state", "destination", "action_required"], name: "index_triage_records_on_queue_and_destination"
    t.index ["snoozed_until"], name: "index_triage_records_on_snoozed_until"
    t.index ["status"], name: "index_triage_records_on_status"
    t.index ["urgency"], name: "index_triage_records_on_urgency"
  end

  add_foreign_key "accuracy_samples", "email_accounts"
  add_foreign_key "accuracy_samples", "email_messages"
  add_foreign_key "analyze_chats", "email_accounts"
  add_foreign_key "analyze_messages", "analyze_chats"
  add_foreign_key "category_label_mappings", "email_accounts"
  add_foreign_key "corrections", "email_accounts"
  add_foreign_key "corrections", "email_messages"
  add_foreign_key "digest_deliveries", "email_accounts"
  add_foreign_key "email_messages", "email_accounts"
  add_foreign_key "gmail_backfills", "email_accounts"
  add_foreign_key "gmail_labels", "email_accounts"
  add_foreign_key "sender_rules", "email_accounts"
  add_foreign_key "sender_stats", "email_accounts"
  add_foreign_key "triage_records", "email_accounts"
  add_foreign_key "triage_records", "email_messages"
end
