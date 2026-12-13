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

ActiveRecord::Schema[8.1].define(version: 2026_12_14_030500) do
  # These are extensions that must be enabled in order to support this database
  enable_extension "pg_catalog.plpgsql"

  create_table "active_storage_attachments", force: :cascade do |t|
    t.bigint "blob_id", null: false
    t.datetime "created_at", null: false
    t.string "name", null: false
    t.bigint "record_id", null: false
    t.string "record_type", null: false
    t.index ["blob_id"], name: "index_active_storage_attachments_on_blob_id"
    t.index ["record_type", "record_id", "name", "blob_id"], name: "index_active_storage_attachments_uniqueness", unique: true
  end

  create_table "active_storage_blobs", force: :cascade do |t|
    t.bigint "byte_size", null: false
    t.string "checksum"
    t.string "content_type"
    t.datetime "created_at", null: false
    t.string "filename", null: false
    t.string "key", null: false
    t.text "metadata"
    t.string "service_name", null: false
    t.index ["key"], name: "index_active_storage_blobs_on_key", unique: true
  end

  create_table "active_storage_variant_records", force: :cascade do |t|
    t.bigint "blob_id", null: false
    t.string "variation_digest", null: false
    t.index ["blob_id", "variation_digest"], name: "index_active_storage_variant_records_uniqueness", unique: true
  end

  create_table "contest_tasks", force: :cascade do |t|
    t.string "assignment", limit: 8
    t.bigint "contest_id", null: false
    t.string "contest_screen_name"
    t.datetime "created_at", null: false
    t.integer "difficulty"
    t.string "task_name"
    t.string "task_screen_name"
    t.datetime "updated_at", null: false
    t.index ["contest_id"], name: "index_contest_tasks_on_contest_id"
  end

  create_table "contests", force: :cascade do |t|
    t.string "contest_name"
    t.string "contest_screen_name"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
  end

  create_table "standing_solve_time_median_bins", force: :cascade do |t|
    t.integer "all_count"
    t.bigint "contest_task_id", null: false
    t.datetime "created_at", null: false
    t.integer "least_rating"
    t.integer "solve_count"
    t.integer "solve_time_median"
    t.datetime "updated_at", null: false
    t.integer "weight"
    t.index ["contest_task_id"], name: "index_standing_solve_time_median_bins_on_contest_task_id"
  end

  create_table "standings", force: :cascade do |t|
    t.integer "accepted"
    t.integer "competition_count"
    t.bigint "contest_id", null: false
    t.datetime "created_at", null: false
    t.bigint "elapsed"
    t.integer "penalty"
    t.integer "rank"
    t.boolean "rated", default: false, null: false
    t.integer "rating_at_that_time"
    t.integer "score"
    t.integer "submission_count"
    t.datetime "updated_at", null: false
    t.boolean "user_deleted"
    t.string "user_name"
    t.index ["contest_id"], name: "index_standings_on_contest_id"
  end

  create_table "standings_solve_times", force: :cascade do |t|
    t.integer "competition_count"
    t.bigint "contest_task_id", null: false
    t.datetime "created_at", null: false
    t.integer "rating_at_that_time"
    t.integer "solve_time"
    t.boolean "solved"
    t.bigint "standing_id", null: false
    t.datetime "updated_at", null: false
    t.index ["contest_task_id", "standing_id"], name: "index_standings_solve_times_on_contest_task_id_and_standing_id", unique: true
    t.index ["contest_task_id"], name: "index_standings_solve_times_on_contest_task_id"
    t.index ["standing_id"], name: "index_standings_solve_times_on_standing_id"
  end

  create_table "target_time_parameters", force: :cascade do |t|
    t.float "a"
    t.float "b"
    t.float "c"
    t.bigint "contest_task_id", null: false
    t.datetime "created_at", null: false
    t.float "k"
    t.datetime "updated_at", null: false
    t.index ["contest_task_id"], name: "index_target_time_parameters_on_contest_task_id", unique: true
  end

  create_table "task_results", force: :cascade do |t|
    t.integer "accepted"
    t.bigint "contest_task_id", null: false
    t.datetime "created_at", null: false
    t.bigint "elapsed"
    t.integer "penalty"
    t.integer "score"
    t.bigint "standing_id", null: false
    t.integer "submission_count"
    t.bigint "submission_id"
    t.string "task_screen_name"
    t.datetime "updated_at", null: false
    t.index ["contest_task_id"], name: "index_task_results_on_contest_task_id"
    t.index ["standing_id", "contest_task_id"], name: "index_task_results_on_standing_id_and_contest_task_id", unique: true
    t.index ["standing_id"], name: "index_task_results_on_standing_id"
  end

  add_foreign_key "active_storage_attachments", "active_storage_blobs", column: "blob_id"
  add_foreign_key "active_storage_variant_records", "active_storage_blobs", column: "blob_id"
  add_foreign_key "contest_tasks", "contests"
  add_foreign_key "standing_solve_time_median_bins", "contest_tasks"
  add_foreign_key "standings", "contests"
  add_foreign_key "standings_solve_times", "contest_tasks"
  add_foreign_key "standings_solve_times", "standings"
  add_foreign_key "target_time_parameters", "contest_tasks"
  add_foreign_key "task_results", "contest_tasks"
  add_foreign_key "task_results", "standings"
end
