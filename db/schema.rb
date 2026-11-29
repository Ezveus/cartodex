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

ActiveRecord::Schema[8.1].define(version: 2026_11_29_100000) do
  create_table "abilities", force: :cascade do |t|
    t.integer "card_id", null: false
    t.datetime "created_at", null: false
    t.text "effect"
    t.string "name"
    t.integer "position"
    t.datetime "updated_at", null: false
    t.index ["card_id"], name: "index_abilities_on_card_id"
  end

  create_table "archetypes", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.string "name", null: false
    t.string "name_normalized"
    t.integer "parent_id"
    t.integer "primary_card_id", null: false
    t.string "primary_fingerprint", null: false
    t.integer "secondary_card_id"
    t.string "secondary_fingerprint", default: "", null: false
    t.string "slug", null: false
    t.datetime "updated_at", null: false
    t.index ["parent_id"], name: "index_archetypes_on_parent_id"
    t.index ["primary_fingerprint", "secondary_fingerprint"], name: "index_archetypes_on_fingerprint_pair", unique: true
    t.index ["slug"], name: "index_archetypes_on_slug", unique: true
    t.check_constraint "slug <> ''", name: "archetypes_slug_not_blank"
  end

  create_table "attacks", force: :cascade do |t|
    t.integer "card_id", null: false
    t.string "cost"
    t.datetime "created_at", null: false
    t.string "damage"
    t.text "effect"
    t.string "name"
    t.integer "position"
    t.datetime "updated_at", null: false
    t.index ["card_id"], name: "index_attacks_on_card_id"
  end

  create_table "card_label_assignments", force: :cascade do |t|
    t.integer "card_id"
    t.integer "card_label_id", null: false
    t.datetime "created_at", null: false
    t.string "fingerprint", null: false
    t.boolean "rejected", default: false, null: false
    t.string "source", null: false
    t.datetime "updated_at", null: false
    t.index ["card_id"], name: "index_card_label_assignments_on_card_id"
    t.index ["card_label_id", "fingerprint"], name: "index_card_label_assignments_on_card_label_id_and_fingerprint", unique: true
    t.index ["fingerprint"], name: "index_card_label_assignments_on_fingerprint"
  end

  create_table "card_labels", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.text "description"
    t.string "family", null: false
    t.string "name", null: false
    t.integer "position", default: 0, null: false
    t.string "slug", null: false
    t.string "source_query"
    t.datetime "updated_at", null: false
    t.index ["family", "position"], name: "index_card_labels_on_family_and_position"
    t.index ["slug"], name: "index_card_labels_on_slug", unique: true
  end

  create_table "card_sets", force: :cascade do |t|
    t.string "block_name"
    t.string "code"
    t.datetime "created_at", null: false
    t.string "logo_url"
    t.string "name"
    t.string "region", default: "international", null: false
    t.date "release_date"
    t.datetime "updated_at", null: false
    t.index ["region", "code"], name: "index_card_sets_on_region_and_code", unique: true
  end

  create_table "cards", force: :cascade do |t|
    t.string "artist"
    t.integer "card_set_id"
    t.string "card_type"
    t.string "cardmarket_url"
    t.datetime "created_at", null: false
    t.text "effect"
    t.string "evolves_from"
    t.string "fingerprint"
    t.integer "hp"
    t.string "image_url"
    t.string "name"
    t.string "name_normalized"
    t.integer "pokemon_subtype_id"
    t.decimal "price_eur", precision: 8, scale: 2
    t.decimal "price_usd", precision: 8, scale: 2
    t.string "rarity"
    t.string "regulation_mark"
    t.string "resistance"
    t.integer "retreat_cost"
    t.string "set_full_name"
    t.string "set_name"
    t.string "set_number"
    t.string "stage"
    t.string "subtype"
    t.string "type_symbol"
    t.datetime "updated_at", null: false
    t.string "weakness"
    t.index ["card_set_id"], name: "index_cards_on_card_set_id"
    t.index ["fingerprint"], name: "index_cards_on_fingerprint"
    t.index ["name", "fingerprint"], name: "index_cards_on_name_and_fingerprint"
    t.index ["pokemon_subtype_id"], name: "index_cards_on_pokemon_subtype_id"
    t.index ["set_name", "set_number"], name: "index_cards_on_set_name_and_set_number", unique: true
  end

  create_table "collections", force: :cascade do |t|
    t.integer "card_id", null: false
    t.datetime "created_at", null: false
    t.string "finish", default: "unknown", null: false
    t.string "language", default: "unknown", null: false
    t.integer "quantity"
    t.datetime "updated_at", null: false
    t.integer "user_id", null: false
    t.index ["card_id"], name: "index_collections_on_card_id"
    t.index ["user_id", "card_id", "language", "finish"], name: "index_collections_on_user_card_and_variant", unique: true
    t.index ["user_id"], name: "index_collections_on_user_id"
  end

  create_table "deck_cards", force: :cascade do |t|
    t.integer "card_id", null: false
    t.datetime "created_at", null: false
    t.integer "deck_id", null: false
    t.integer "owned_copies", default: 0, null: false
    t.integer "quantity"
    t.datetime "updated_at", null: false
    t.index ["card_id"], name: "index_deck_cards_on_card_id"
    t.index ["deck_id", "card_id"], name: "index_deck_cards_on_deck_id_and_card_id", unique: true
    t.index ["deck_id"], name: "index_deck_cards_on_deck_id"
  end

  create_table "deck_results", force: :cascade do |t|
    t.integer "archetype_id"
    t.datetime "created_at", null: false
    t.integer "deck_id", null: false
    t.integer "deck_version_id", null: false
    t.string "match_format", default: "bo1", null: false
    t.text "notes"
    t.datetime "played_at"
    t.string "result"
    t.integer "round"
    t.string "score"
    t.integer "tournament_entry_id"
    t.datetime "updated_at", null: false
    t.index ["archetype_id"], name: "index_deck_results_on_archetype_id"
    t.index ["deck_id"], name: "index_deck_results_on_deck_id"
    t.index ["deck_version_id"], name: "index_deck_results_on_deck_version_id"
    t.index ["tournament_entry_id", "round"], name: "index_deck_results_on_tournament_entry_id_and_round", unique: true, where: "tournament_entry_id IS NOT NULL AND round IS NOT NULL"
    t.index ["tournament_entry_id"], name: "index_deck_results_on_tournament_entry_id"
    t.check_constraint "result <> 'bye' OR tournament_entry_id IS NOT NULL", name: "deck_results_bye_within_participation"
    t.check_constraint "(tournament_entry_id IS NULL AND round IS NULL) OR (tournament_entry_id IS NOT NULL AND round IS NOT NULL AND round > 0)", name: "deck_results_round_within_participation"
  end

  create_table "deck_version_cards", force: :cascade do |t|
    t.integer "card_id", null: false
    t.datetime "created_at", null: false
    t.integer "deck_version_id", null: false
    t.integer "quantity", null: false
    t.datetime "updated_at", null: false
    t.index ["card_id"], name: "index_deck_version_cards_on_card_id"
    t.index ["deck_version_id", "card_id"], name: "index_deck_version_cards_on_deck_version_id_and_card_id", unique: true
    t.check_constraint "quantity > 0", name: "deck_version_cards_quantity_positive"
  end

  create_table "deck_versions", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.integer "deck_id", null: false
    t.datetime "effective_at", null: false
    t.string "format", null: false
    t.string "other_format_name"
    t.integer "standard_pool_id"
    t.datetime "updated_at", null: false
    t.index ["deck_id", "effective_at"], name: "index_deck_versions_on_deck_id_and_effective_at"
    t.index ["standard_pool_id"], name: "index_deck_versions_on_standard_pool_id"
  end

  create_table "decks", force: :cascade do |t|
    t.integer "archetype_id"
    t.datetime "created_at", null: false
    t.text "description"
    t.string "format", default: "standard", null: false
    t.string "key", null: false
    t.string "name"
    t.string "name_normalized"
    t.string "other_format_name"
    t.boolean "physical", default: false, null: false
    t.boolean "shared", default: false, null: false
    t.integer "standard_pool_id"
    t.boolean "tcg_live", default: false, null: false
    t.datetime "updated_at", null: false
    t.integer "user_id"
    t.index ["archetype_id"], name: "index_decks_on_archetype_id"
    t.index ["key"], name: "index_decks_on_key", unique: true
    t.index ["shared", "created_at"], name: "index_decks_on_shared_and_created_at"
    t.index ["standard_pool_id"], name: "index_decks_on_standard_pool_id"
    t.index ["user_id"], name: "index_decks_on_user_id"
  end

  create_table "imports", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.json "created_standing_ids", default: [], null: false
    t.json "enriched_standing_ids", default: [], null: false
    t.text "error_message"
    t.string "kind", null: false
    t.string "label", null: false
    t.json "receipt", default: [], null: false
    t.string "status", default: "pending", null: false
    t.integer "tournament_id"
    t.datetime "updated_at", null: false
    t.integer "user_id", null: false
    t.json "replay_params", default: {}, null: false
    t.index ["kind", "status"], name: "index_imports_on_kind_and_status"
    t.index ["tournament_id"], name: "index_imports_on_tournament_id"
    t.index ["user_id", "status"], name: "index_imports_on_user_id_and_status"
    t.index ["user_id"], name: "index_imports_on_user_id"
  end

  create_table "limitless_archetype_mappings", force: :cascade do |t|
    t.integer "archetype_id", null: false
    t.datetime "created_at", null: false
    t.string "label", null: false
    t.integer "limitless_deck_id", null: false
    t.integer "limitless_variant"
    t.datetime "updated_at", null: false
    t.index ["archetype_id"], name: "index_limitless_archetype_mappings_on_archetype_id"
    t.index ["limitless_deck_id", "limitless_variant"], name: "index_limitless_mappings_on_deck_and_variant", unique: true, where: "limitless_variant IS NOT NULL"
    t.index ["limitless_deck_id"], name: "index_limitless_mappings_on_base_deck", unique: true, where: "limitless_variant IS NULL"
  end

  create_table "oauth_access_grants", force: :cascade do |t|
    t.integer "application_id", null: false
    t.string "code_challenge"
    t.string "code_challenge_method"
    t.datetime "created_at", null: false
    t.integer "expires_in", null: false
    t.text "redirect_uri", null: false
    t.integer "resource_owner_id", null: false
    t.datetime "revoked_at"
    t.string "scopes", default: "", null: false
    t.string "token", null: false
    t.index ["application_id"], name: "index_oauth_access_grants_on_application_id"
    t.index ["resource_owner_id"], name: "index_oauth_access_grants_on_resource_owner_id"
    t.index ["token"], name: "index_oauth_access_grants_on_token", unique: true
  end

  create_table "oauth_access_tokens", force: :cascade do |t|
    t.integer "application_id", null: false
    t.datetime "created_at", null: false
    t.integer "expires_in"
    t.string "previous_refresh_token", default: "", null: false
    t.string "refresh_token"
    t.integer "resource_owner_id"
    t.datetime "revoked_at"
    t.string "scopes"
    t.string "token", null: false
    t.index ["application_id"], name: "index_oauth_access_tokens_on_application_id"
    t.index ["refresh_token"], name: "index_oauth_access_tokens_on_refresh_token", unique: true
    t.index ["resource_owner_id"], name: "index_oauth_access_tokens_on_resource_owner_id"
    t.index ["token"], name: "index_oauth_access_tokens_on_token", unique: true
  end

  create_table "oauth_applications", force: :cascade do |t|
    t.boolean "confidential", default: true, null: false
    t.datetime "created_at", null: false
    t.string "name", null: false
    t.text "redirect_uri", null: false
    t.string "scopes", default: "", null: false
    t.string "secret", null: false
    t.string "uid", null: false
    t.datetime "updated_at", null: false
    t.index ["uid"], name: "index_oauth_applications_on_uid", unique: true
  end

  create_table "pokemon_subtypes", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.string "name"
    t.integer "prize_cards_on_ko"
    t.boolean "rule_box"
    t.text "rule_text"
    t.datetime "updated_at", null: false
  end

  create_table "standard_pools", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.integer "first_card_set_id", null: false
    t.integer "last_card_set_id", null: false
    t.date "legal_on", null: false
    t.json "regulation_marks", null: false
    t.date "released_on", null: false
    t.datetime "updated_at", null: false
    t.index ["first_card_set_id", "last_card_set_id"], name: "index_standard_pools_on_bounds", unique: true
    t.index ["first_card_set_id"], name: "index_standard_pools_on_first_card_set_id"
    t.index ["last_card_set_id"], name: "index_standard_pools_on_last_card_set_id"
  end

  create_table "tournament_entries", force: :cascade do |t|
    t.integer "championship_points"
    t.datetime "created_at", null: false
    t.integer "deck_id", null: false
    t.integer "deck_version_id", null: false
    t.integer "participant_count"
    t.integer "placement"
    t.integer "tournament_id", null: false
    t.integer "tournament_profile_id"
    t.datetime "updated_at", null: false
    t.integer "user_id", null: false
    t.index ["deck_id"], name: "index_tournament_entries_on_deck_id"
    t.index ["deck_version_id"], name: "index_tournament_entries_on_deck_version_id"
    t.index ["tournament_id", "tournament_profile_id"], name: "index_tournament_entries_on_tournament_and_profile", unique: true, where: "tournament_profile_id IS NOT NULL"
    t.index ["tournament_id", "user_id"], name: "index_tournament_entries_on_tournament_and_user", unique: true, where: "tournament_profile_id IS NULL"
    t.index ["tournament_id"], name: "index_tournament_entries_on_tournament_id"
    t.index ["tournament_profile_id"], name: "index_tournament_entries_on_tournament_profile_id"
    t.index ["user_id"], name: "index_tournament_entries_on_user_id"
  end

  create_table "tournament_profiles", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.date "date_of_birth", null: false
    t.string "player_id", null: false
    t.string "player_name", null: false
    t.datetime "updated_at", null: false
    t.integer "user_id", null: false
    t.index ["player_id"], name: "index_tournament_profiles_on_player_id", unique: true
    t.index ["user_id"], name: "index_tournament_profiles_on_user_id"
  end

  create_table "tournament_standings", force: :cascade do |t|
    t.integer "archetype_id", null: false
    t.datetime "created_at", null: false
    t.integer "created_by_id"
    t.integer "deck_id"
    t.string "division", null: false
    t.string "list_digest"
    t.integer "losses"
    t.integer "placement"
    t.string "player_name", null: false
    t.string "player_name_normalized", null: false
    t.string "player_slug"
    t.integer "ties"
    t.integer "tournament_entry_id"
    t.integer "tournament_id", null: false
    t.datetime "updated_at", null: false
    t.integer "wins"
    t.index ["archetype_id", "player_slug", "list_digest"], name: "index_tournament_standings_on_dedup_key"
    t.index ["archetype_id"], name: "index_tournament_standings_on_archetype_id"
    t.index ["created_by_id"], name: "index_tournament_standings_on_created_by_id"
    t.index ["deck_id"], name: "index_tournament_standings_on_deck_id"
    t.index ["tournament_entry_id"], name: "index_tournament_standings_on_claimed_entry", unique: true, where: "tournament_entry_id IS NOT NULL"
    t.index ["tournament_id", "division", "placement"], name: "index_tournament_standings_on_event_division_placement"
    t.index ["tournament_id", "player_name_normalized", "division"], name: "index_tournament_standings_on_event_and_player", unique: true
    t.index ["tournament_id"], name: "index_tournament_standings_on_tournament_id"
  end

  create_table "tournaments", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.integer "created_by_id"
    t.date "date", null: false
    t.string "external_key"
    t.string "format", default: "standard", null: false
    t.integer "junior_participant_count"
    t.integer "masters_participant_count"
    t.string "name", null: false
    t.string "name_normalized", null: false
    t.boolean "online", default: false, null: false
    t.integer "open_participant_count"
    t.string "other_format_name"
    t.integer "senior_participant_count"
    t.integer "standard_pool_id"
    t.string "tier", default: "regional", null: false
    t.datetime "updated_at", null: false
    t.index ["created_by_id"], name: "index_tournaments_on_created_by_id"
    t.index ["date"], name: "index_tournaments_on_date"
    t.index ["external_key"], name: "index_tournaments_on_external_key", unique: true, where: "external_key IS NOT NULL"
    t.index ["name_normalized", "date"], name: "index_tournaments_on_name_normalized_and_date", unique: true, where: "online = 0"
    t.index ["online", "date"], name: "index_tournaments_on_online_and_date"
    t.index ["standard_pool_id"], name: "index_tournaments_on_standard_pool_id"
  end

  create_table "users", force: :cascade do |t|
    t.boolean "admin", default: false, null: false
    t.datetime "api_token_created_at"
    t.string "api_token_digest"
    t.datetime "api_token_expires_at"
    t.datetime "api_token_last_used_at"
    t.datetime "created_at", null: false
    t.string "email", default: "", null: false
    t.string "encrypted_password", default: "", null: false
    t.datetime "remember_created_at"
    t.datetime "reset_password_sent_at"
    t.string "reset_password_token"
    t.datetime "updated_at", null: false
    t.datetime "search_engine_announced_at"
    t.index ["api_token_digest"], name: "index_users_on_api_token_digest", unique: true
    t.index ["email"], name: "index_users_on_email", unique: true
    t.index ["reset_password_token"], name: "index_users_on_reset_password_token", unique: true
  end

  add_foreign_key "abilities", "cards"
  add_foreign_key "archetypes", "archetypes", column: "parent_id"
  add_foreign_key "archetypes", "cards", column: "primary_card_id"
  add_foreign_key "archetypes", "cards", column: "secondary_card_id"
  add_foreign_key "attacks", "cards"
  add_foreign_key "card_label_assignments", "card_labels"
  add_foreign_key "card_label_assignments", "cards"
  add_foreign_key "cards", "card_sets"
  add_foreign_key "cards", "pokemon_subtypes"
  add_foreign_key "collections", "cards"
  add_foreign_key "collections", "users"
  add_foreign_key "deck_cards", "cards"
  add_foreign_key "deck_cards", "decks"
  add_foreign_key "deck_results", "archetypes"
  add_foreign_key "deck_results", "deck_versions"
  add_foreign_key "deck_results", "decks"
  add_foreign_key "deck_results", "tournament_entries"
  add_foreign_key "deck_version_cards", "cards"
  add_foreign_key "deck_version_cards", "deck_versions"
  add_foreign_key "deck_versions", "decks"
  add_foreign_key "deck_versions", "standard_pools"
  add_foreign_key "decks", "archetypes"
  add_foreign_key "decks", "standard_pools"
  add_foreign_key "decks", "users"
  add_foreign_key "imports", "tournaments"
  add_foreign_key "imports", "users"
  add_foreign_key "limitless_archetype_mappings", "archetypes"
  add_foreign_key "oauth_access_grants", "oauth_applications", column: "application_id"
  add_foreign_key "oauth_access_tokens", "oauth_applications", column: "application_id"
  add_foreign_key "standard_pools", "card_sets", column: "first_card_set_id"
  add_foreign_key "standard_pools", "card_sets", column: "last_card_set_id"
  add_foreign_key "tournament_entries", "deck_versions"
  add_foreign_key "tournament_entries", "decks"
  add_foreign_key "tournament_entries", "tournament_profiles"
  add_foreign_key "tournament_entries", "tournaments"
  add_foreign_key "tournament_entries", "users"
  add_foreign_key "tournament_profiles", "users"
  add_foreign_key "tournament_standings", "archetypes"
  add_foreign_key "tournament_standings", "decks"
  add_foreign_key "tournament_standings", "tournament_entries"
  add_foreign_key "tournament_standings", "tournaments"
  add_foreign_key "tournament_standings", "users", column: "created_by_id"
  add_foreign_key "tournaments", "standard_pools"
  add_foreign_key "tournaments", "users", column: "created_by_id"
end
