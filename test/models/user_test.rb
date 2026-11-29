require "test_helper"

class UserTest < ActiveSupport::TestCase
  test "regenerate_api_token returns a raw token and stores only its digest" do
    user = User.create!(email: "regen-user@example.com", password: "password123")

    raw = user.regenerate_api_token

    assert raw.present?
    assert_not_equal raw, user.api_token_digest
    assert_equal User.digest_api_token(raw), user.api_token_digest
  end

  test "regenerate_api_token rotates the token on subsequent calls" do
    user = User.create!(email: "regen-user-2@example.com", password: "password123")

    first_raw = user.regenerate_api_token
    first_digest = user.api_token_digest
    second_raw = user.regenerate_api_token

    assert_not_equal first_raw, second_raw
    assert_not_equal first_digest, user.api_token_digest
  end

  test "authenticate_api_token finds the user matching the raw token" do
    user = User.create!(email: "auth-user@example.com", password: "password123")
    raw = user.regenerate_api_token

    assert_equal user, User.authenticate_api_token(raw)
  end

  test "authenticate_api_token returns nil for a wrong token" do
    user = User.create!(email: "auth-user-2@example.com", password: "password123")
    user.regenerate_api_token

    assert_nil User.authenticate_api_token("wrong")
  end

  test "authenticate_api_token returns nil for blank input" do
    assert_nil User.authenticate_api_token(nil)
    assert_nil User.authenticate_api_token("")
  end

  test "regenerate_api_token stamps created_at and a 90-day expiry by default" do
    user = User.create!(email: "lifetime-default@example.com", password: "password123")

    user.regenerate_api_token

    assert_not_nil user.api_token_created_at
    assert_in_delta 90.days.from_now.to_i, user.api_token_expires_at.to_i, 60
  end

  test "regenerate_api_token with a nil lifetime never expires" do
    user = User.create!(email: "lifetime-never@example.com", password: "password123")

    user.regenerate_api_token(expires_in: nil)

    assert_nil user.api_token_expires_at
    assert_not user.api_token_expired?
  end

  test "authenticate_api_token rejects an expired token" do
    user = User.create!(email: "expired@example.com", password: "password123")
    raw = user.regenerate_api_token
    user.update_column(:api_token_expires_at, 1.day.ago)

    assert_nil User.authenticate_api_token(raw)
  end

  test "authenticate_api_token accepts a token whose expiry is still ahead" do
    user = User.create!(email: "unexpired@example.com", password: "password123")
    raw = user.regenerate_api_token(expires_in: 30.days)

    assert_equal user, User.authenticate_api_token(raw)
  end

  test "authenticate_api_token accepts a token with no expiry" do
    user = User.create!(email: "no-expiry@example.com", password: "password123")
    raw = user.regenerate_api_token(expires_in: nil)

    assert_equal user, User.authenticate_api_token(raw)
  end

  test "revoke_api_token! leaves the user with no token at all" do
    user = User.create!(email: "revoke@example.com", password: "password123")
    raw = user.regenerate_api_token
    user.update_column(:api_token_last_used_at, Time.current)

    user.revoke_api_token!

    assert_nil User.authenticate_api_token(raw)
    assert_not user.api_token?
    assert_nil user.api_token_digest
    assert_nil user.api_token_created_at
    assert_nil user.api_token_expires_at
    assert_nil user.api_token_last_used_at
  end

  test "TOKEN_LIFETIMES is the single source of the default lifetime" do
    assert_equal 90.days, User::TOKEN_LIFETIMES.fetch(User::DEFAULT_LIFETIME_KEY)
    assert_equal 30.days, User::TOKEN_LIFETIMES.fetch("30d")
    assert_equal 1.year, User::TOKEN_LIFETIMES.fetch("1y")
    assert_nil User::TOKEN_LIFETIMES.fetch("never")
  end

  test "authenticate_api_token records the first use" do
    user = User.create!(email: "usage-first@example.com", password: "password123")
    raw = user.regenerate_api_token

    assert_nil user.api_token_last_used_at

    User.authenticate_api_token(raw)

    assert_not_nil user.reload.api_token_last_used_at
  end

  test "authenticate_api_token does not write again within the throttle interval" do
    user = User.create!(email: "usage-throttled@example.com", password: "password123")
    raw = user.regenerate_api_token

    User.authenticate_api_token(raw)
    first = user.reload.api_token_last_used_at

    travel 30.minutes do
      User.authenticate_api_token(raw)
    end

    assert_equal first.to_i, user.reload.api_token_last_used_at.to_i
  end

  test "authenticate_api_token writes again once the throttle interval has passed" do
    user = User.create!(email: "usage-refreshed@example.com", password: "password123")
    raw = user.regenerate_api_token

    User.authenticate_api_token(raw)
    first = user.reload.api_token_last_used_at

    travel 2.hours do
      User.authenticate_api_token(raw)
    end

    assert_operator user.reload.api_token_last_used_at, :>, first
  end

  test "touch_api_token_usage swallows a write-lock timeout rather than failing the caller" do
    user = User.create!(email: "usage-timeout@example.com", password: "password123")
    user.regenerate_api_token
    user.define_singleton_method(:update_column) { |*| raise ActiveRecord::StatementTimeout, "database is locked" }

    assert_nothing_raised { user.touch_api_token_usage }
  end

  # StatementTimeout is only the busy case. A full disk and a read-only mount
  # reach the app as bare StatementInvalid, and the MCP auth path is otherwise
  # read-only: a tool call that only needed to read must not 500 because the
  # telemetry stamp could not be written.
  test "touch_api_token_usage swallows every write failure, not just the busy one" do
    user = User.create!(email: "usage-unwritable@example.com", password: "password123")
    user.regenerate_api_token

    [ "database or disk is full", "attempt to write a readonly database" ].each do |message|
      user.define_singleton_method(:update_column) { |*| raise ActiveRecord::StatementInvalid, message }

      assert_nothing_raised { user.touch_api_token_usage }
    end
  end

  test "touch_api_token_usage leaves the connection's busy_timeout as it found it" do
    user = User.create!(email: "usage-pragma@example.com", password: "password123")
    user.regenerate_api_token
    before = ActiveRecord::Base.connection.query_value("PRAGMA busy_timeout")

    user.touch_api_token_usage

    assert_not_nil user.reload.api_token_last_used_at, "sanity: the stamp must have been written"
    assert_equal before, ActiveRecord::Base.connection.query_value("PRAGMA busy_timeout")
  end

  test "touch_api_token_usage restores busy_timeout even when the write fails" do
    user = User.create!(email: "usage-pragma-failure@example.com", password: "password123")
    user.regenerate_api_token
    user.define_singleton_method(:update_column) { |*| raise ActiveRecord::StatementInvalid, "database is locked" }
    before = ActiveRecord::Base.connection.query_value("PRAGMA busy_timeout")

    user.touch_api_token_usage

    assert_equal before, ActiveRecord::Base.connection.query_value("PRAGMA busy_timeout")
  end

  test "lifetime_for resolves known keys and falls back to the default" do
    assert_equal 30.days, User.lifetime_for("30d")
    assert_equal 1.year, User.lifetime_for("1y")
    assert_nil User.lifetime_for("never"), "never is a known key whose value is nil, not a miss"
    assert_equal 90.days, User.lifetime_for("bogus")
    assert_equal 90.days, User.lifetime_for(nil)
  end

  test "lifetime_key? tells a known key from an unknown one" do
    assert User.lifetime_key?("30d")
    assert User.lifetime_key?("never")
    assert_not User.lifetime_key?("bogus")
    assert_not User.lifetime_key?(nil)
  end

  test "api_token_lifetime_key reports the lifetime the token was issued with" do
    user = User.create!(email: "lifetime-key@example.com", password: "password123")

    assert_equal User::DEFAULT_LIFETIME_KEY, user.api_token_lifetime_key, "no token yet"

    { "30d" => 30.days, "90d" => 90.days, "1y" => 1.year, "never" => nil }.each do |key, duration|
      user.regenerate_api_token(expires_in: duration)

      assert_equal key, user.api_token_lifetime_key
    end
  end

  test "api_token_lifetime_key falls back to the default for a span matching no option" do
    user = User.create!(email: "lifetime-key-odd@example.com", password: "password123")
    user.regenerate_api_token(expires_in: 7.days)

    assert_equal User::DEFAULT_LIFETIME_KEY, user.api_token_lifetime_key
  end

  test "api_token_lifetime_key falls back to the default for a legacy token with no created_at" do
    user = User.create!(email: "lifetime-key-legacy@example.com", password: "password123")
    user.regenerate_api_token(expires_in: 30.days)
    user.update_column(:api_token_created_at, nil)

    assert_equal User::DEFAULT_LIFETIME_KEY, user.reload.api_token_lifetime_key
  end

  # Two associations refuse dependent: :destroy while a participation still points at them —
  # TournamentProfile#tournament_entries and Deck#tournament_entries, both restrict_with_error —
  # and Devise's "Cancel my account" reaches this same #destroy, so either could plausibly break
  # the whole flow. Neither does, and the only reason is declaration order: `has_many
  # :tournament_entries, dependent: :destroy` sits ahead of both :decks and :tournament_profiles
  # in user.rb, dependent callbacks run in the order they are declared, so every entry is gone
  # before anything gets the chance to refuse. Moving :tournament_entries back below either of
  # them is what should turn this test red.
  test "cancelling the account removes the user, their entries and their profiles together" do
    user = User.create!(email: "cancelling@example.com", password: "password123")
    deck = Deck.create!(user: user, name: "Farewell Deck", standard_pool: standard_pools(:twm_por))
    profile = user.tournament_profiles.create!(
      player_name: "Departing Player", player_id: "9000001", date_of_birth: Date.new(2000, 1, 1)
    )
    entry = user.tournament_entries.create!(
      tournament: tournaments(:one), deck: deck, deck_version: deck_version_for(deck), tournament_profile: profile
    )

    assert user.destroy, user.errors.full_messages.to_sentence

    assert_not User.exists?(user.id)
    assert_not TournamentEntry.exists?(entry.id)
    assert_not TournamentProfile.exists?(profile.id)
  end

  # The entries go first (see above), and each releases its results before its deck takes them:
  # a participation holding a bye and rounded results must not make the account undeletable
  # through the CHECKs on deck_results.
  test "cancelling the account goes through a participation holding a bye and rounded results" do
    user = User.create!(email: "bye-holder@example.com", password: "password123")
    deck = Deck.create!(user: user, name: "Swiss Deck", standard_pool: standard_pools(:twm_por))
    entry = user.tournament_entries.create!(tournament: tournaments(:one), deck: deck, deck_version: deck_version_for(deck))
    (1..3).each { |round| deck.deck_results.create!(result: "loss", tournament_entry: entry, round: round) }
    deck.deck_results.create!(result: "bye", tournament_entry: entry, round: 4)

    assert user.destroy, user.errors.full_messages.to_sentence

    assert_not User.exists?(user.id)
    assert_not TournamentEntry.exists?(entry.id)
    assert_equal 0, DeckResult.where(deck_id: deck.id).count
  end

  # created_by is the only trace of who typed a standing, on a wiki-editable public sheet
  # anyone may correct — unlike :tournament_entries above, TournamentStanding#created_by is
  # optional, so this is :nullify, not :destroy, and it carries none of that association's
  # declaration-order weight: nothing here is restrict_with_error, so nothing can race it.
  test "cancelling the account nullifies created_by on a standing they typed, leaving the standing itself" do
    user = User.create!(email: "scorekeeper@example.com", password: "password123")
    standing = tournaments(:one).standings.create!(
      player_name: "Departing Scorekeeper", division: "senior", archetype: archetypes(:standings_marker), created_by: user
    )

    assert user.destroy, user.errors.full_messages.to_sentence

    assert TournamentStanding.exists?(standing.id)
    assert_nil standing.reload.created_by_id
  end

  test "an expired token records no usage" do
    user = User.create!(email: "usage-expired@example.com", password: "password123")
    raw = user.regenerate_api_token
    user.update_column(:api_token_expires_at, 1.day.ago)

    User.authenticate_api_token(raw)

    assert_nil user.reload.api_token_last_used_at
  end

  test "acknowledge_search_engine_announcement! records it, and a later call keeps the first time" do
    user = User.create!(email: "announce@example.com", password: "password123")
    assert user.search_engine_announcement_pending?

    user.acknowledge_search_engine_announcement!
    first = user.reload.search_engine_announced_at
    assert_not_nil first
    assert_not user.search_engine_announcement_pending?

    travel 1.hour do
      User.find(user.id).acknowledge_search_engine_announcement!
    end
    assert_equal first, user.reload.search_engine_announced_at
  end

  # Two tabs acknowledging at once load the same member twice, both still pending in memory: the
  # conditional UPDATE is what keeps the second from overwriting the first.
  test "acknowledge_search_engine_announcement! does not overwrite an acknowledgement made by another copy" do
    user = User.create!(email: "announce-race@example.com", password: "password123")
    other_tab = User.find(user.id)

    user.acknowledge_search_engine_announcement!
    first = User.find(user.id).search_engine_announced_at

    travel 1.hour do
      other_tab.acknowledge_search_engine_announcement!
    end
    assert_equal first, User.find(user.id).search_engine_announced_at
  end

  # A tab opened before the acknowledgement still sends its own DELETE when it is shown: once the
  # member is acknowledged, that call must not cost a write.
  test "acknowledge_search_engine_announcement! issues no query once acknowledged" do
    user = users(:one)
    assert_not user.search_engine_announcement_pending?

    assert_equal 0, count_queries { user.acknowledge_search_engine_announcement! }
  end

  test "acknowledge_search_engine_announcement! leaves it pending rather than fail on a busy database" do
    user = User.create!(email: "announce-busy@example.com", password: "password123")

    user.define_singleton_method(:with_brief_write_wait) { |*| raise ActiveRecord::StatementTimeout, "database is locked" }
    assert_nothing_raised { user.acknowledge_search_engine_announcement! }
    user.singleton_class.remove_method(:with_brief_write_wait)

    assert User.find(user.id).search_engine_announcement_pending?, "a busy lock must leave it for the next page"
    user.acknowledge_search_engine_announcement!
    assert_not user.reload.search_engine_announcement_pending?
  end
end
