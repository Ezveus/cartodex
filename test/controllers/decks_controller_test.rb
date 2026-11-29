require "test_helper"

class DecksControllerTest < ActionDispatch::IntegrationTest
  include Devise::Test::IntegrationHelpers

  setup do
    @user = users(:one)
    @deck = decks(:one)
    @deck.update!(user: @user, name: "Original", description: "Desc")
    sign_in @user
  end

  # A reprint of a fixture card, created for real and then forced onto the fixture's literal
  # fingerprint: fixtures bypass compute_fingerprint, so a created twin would otherwise take a
  # fingerprint of its own and be no reprint at all. Same as Cards::PrintingsTest's helper.
  def reprint(card, set_name:, set_number:, card_set: nil)
    Card.create!(
      name: card.name, card_type: card.card_type, hp: card.hp, type_symbol: card.type_symbol,
      retreat_cost: card.retreat_cost, stage: card.stage, card_set: card_set,
      set_name: set_name, set_number: set_number, rarity: "Common"
    ).tap { |twin| twin.update_column(:fingerprint, card.fingerprint) }
  end

  # The deck B5 renders for both readers: physical, Honedge backed by its one owned copy, and
  # Budew split across two printings with ASC 16 all proxies and no free ASC copy. That is what
  # makes each owner control appear — the allocation stepper (physical), ⇄ (a second printing in
  # the deck), "+ add to my collection" (ASC 16 plays proxies; AllocationUiTest holds when the
  # button is and is not offered), the owned note (POR 3, owned and not played) and the "Other
  # printings" disclosure that fetches the rest (TWM 9, neither) — so every absence asserted of the
  # visitor's page is one the owner's page really renders.
  def shared_split_deck
    @deck.update!(shared: true, physical: true)
    @deck.deck_cards.find_by!(card: cards(:honedge)).update!(owned_copies: 1)
    @deck.deck_cards.create!(card: cards(:budew_asc), quantity: 2, owned_copies: 0)
    @deck.deck_cards.create!(card: cards(:budew_pre), quantity: 1, owned_copies: 0)
    # Fixtures carry no image_url, and Phlex omits a nil data attribute, so the preview URL would
    # be missing on every row and the export assertions below would prove nothing.
    %i[honedge budew_asc budew_pre].each { |name| cards(name).update!(image_url: "https://example.test/#{name}.png") }
    # After that update!, which re-runs compute_fingerprint: the twin must copy the fingerprint the
    # two in-deck printings carry now, not the fixture's literal.
    @user.collections.create!(card: reprint(cards(:budew_asc), set_name: "POR", set_number: "3"), quantity: 1)
    reprint(cards(:budew_asc), set_name: "TWM", set_number: "9")
  end

  OWNER_ONLY = {
    write: "[data-action~='deck-rows#write']", owned_note: ".deck-printing-owned",
    others: "[data-action~='deck-rows#others']",
    move: ".deck-printing-move", row_key: "[data-row-key]", collect: ".deck-card-collect",
    alloc: ".deck-card-alloc"
  }.freeze

  test "a signed-in stranger sees a shared deck's decklist and none of its owner controls" do
    shared_split_deck
    sign_in users(:two)

    get deck_path(@deck)

    assert_response :success
    assert_select "h1", text: @deck.name
    # The DOM contract the image export depends on — the export is public, so these are
    # requirements, not incidental markup.
    assert_select ".deck-show-header h1"
    assert_select ".deck-card-item[data-card-preview-url]", count: 3
    assert_select ".deck-show-container[data-controller~=disclosure]"

    # The whole point of a separate view is that it cannot render these. shared_split_deck makes
    # each one non-vacuous: the owner's request below, on the very same deck, carries every one.
    OWNER_ONLY.each { |name, selector| assert_select selector, { count: 0 }, "#{name} leaked to a stranger" }
    assert_select ".deck-badges .badge", text: "Proxies", count: 0
    assert_select "a[href=?]", edit_deck_path(@deck), count: 0
    assert_select "button", text: "Log Result", count: 0
    assert_select ".deck-card-search", count: 0
  end

  # What makes every absence assertion above meaningful.
  test "the owner sees every one of those controls on the same deck" do
    shared_split_deck

    get deck_path(@deck)

    assert_response :success
    OWNER_ONLY.each { |name, selector| assert_select selector, { minimum: 1 }, "the owner's page lost #{name}" }
  end

  # B1: a section heading's "unique" counts cards, not printings — the unit the page now shows a
  # row for. Budew in two printings is one card.
  test "a heading counts a card split across two printings once, on both pages" do
    @deck.update!(shared: true)
    @deck.deck_cards.create!(card: cards(:budew_pre), quantity: 1)
    @deck.deck_cards.create!(card: cards(:budew_asc), quantity: 2)

    get deck_path(@deck)
    assert_select ".deck-section h2", text: "Pokémon (4 — 2 unique)"

    sign_in users(:two)
    get deck_path(@deck)
    assert_select ".deck-section h2", text: "Pokémon (4 — 2 unique)"
  end

  # B2, type view: one row per card, whatever the number of printings it is played in.
  test "the type view renders one row per card" do
    @deck.deck_cards.create!(card: cards(:budew_pre), quantity: 1)
    @deck.deck_cards.create!(card: cards(:budew_asc), quantity: 2)

    get deck_path(@deck)

    assert_select "li.deck-fingerprint[data-fingerprint-key=budew_shared]", count: 1
    assert_select "li.deck-fingerprint[data-row-key=budew_shared]", count: 1
    assert_select "li.deck-fingerprint", count: 2
    assert_select ".deck-card-name", text: "Budew", count: 1
  end

  # B3: the image export reads `.deck-card-item`/`.deck-card-qty` and must list each printing once
  # — never the row's total as well, which is why the summary line prints `.deck-card-total` and
  # is not an item.
  test "both pages hand the image export each printing once and the total nowhere it reads" do
    deck = @user.decks.create!(name: "Budews", shared: true, standard_pool: standard_pools(:twm_por))
    deck.deck_cards.create!(card: cards(:budew_pre), quantity: 1)
    deck.deck_cards.create!(card: cards(:budew_asc), quantity: 2)

    [ -> { }, -> { sign_in users(:two) } ].each do |as_reader|
      as_reader.call
      get deck_path(deck)

      assert_response :success
      assert_select ".deck-card-item", count: 2
      assert_equal [ 1, 2 ], css_select(".deck-card-item .deck-card-qty").map { |node| node.text.to_i }.sort
      assert_select ".deck-card-total", count: 1, text: "3"
      assert_select ".deck-card-item .deck-card-total", count: 0
    end
  end

  # B4: a card held in one printing shows that printing on its own line, so its expansion lists
  # only the others; and a card the catalogue holds once has nothing to expand at all.
  test "a single printing's expansion does not repeat it, and only a reprinted card expands" do
    honedge = cards(:honedge)
    asc = reprint(honedge, set_name: "ASC", set_number: "99", card_set: card_sets(:asc))
    @deck.deck_cards.create!(card: cards(:doublade), quantity: 1)

    get deck_path(@deck)

    assert_response :success
    assert_select "li.deck-fingerprint[data-fingerprint-key=honedge_fp] .deck-printings-toggle" \
                  "[aria-expanded=false][aria-controls=deck-printings-honedge_fp][data-action='disclosure#toggle']"
    assert_select "li.deck-fingerprint[data-fingerprint-key=doublade_fp] .deck-printings-toggle", count: 0
    assert_select "li.deck-fingerprint[data-fingerprint-key=doublade_fp] .deck-printing-list", count: 0
    # ASC 99 is the only other printing, so the expansion holds nothing but the disclosure that
    # fetches it (Api::DeckCardsControllerTest covers the sub-rows it answers).
    assert_select "#deck-printings-honedge_fp[hidden] > li", count: 1
    assert_select "#deck-printings-honedge_fp[hidden] > li.deck-printing-others" do
      assert_select ".deck-printings-others-toggle", text: "Other printings (1)"
      assert_select "ul#deck-printings-others-honedge_fp[hidden][data-deck-rows-pending]:empty"
    end
    assert_select ".deck-card-set", text: "ASC 99", count: 0
    assert_select "[data-focus-key=qty-plus-#{asc.id}]", count: 0
    assert_select "[data-focus-key=qty-plus-#{honedge.id}]", count: 1

    # The public page expands only a card the deck plays in several printings.
    @deck.update!(shared: true)
    @deck.deck_cards.create!(card: cards(:budew_pre), quantity: 1)
    @deck.deck_cards.create!(card: cards(:budew_asc), quantity: 1)
    sign_in users(:two)
    get deck_path(@deck)

    assert_select ".deck-printings-toggle", count: 1
    assert_select "li.deck-fingerprint .deck-printings-toggle[aria-controls=deck-printings-budew_shared]"
  end

  # B6: the owner's expanded row follows the catalogue (newest set first, a set-less printing
  # last), while the public page, which may not query `card_sets`, orders by set code then number.
  # POR (2026-01-16) is newer than ASC (2025-11-07) while "ASC" < "POR", so the two orders differ.
  test "the owner's printings follow the catalogue and the public page's follow the set code" do
    budew = cards(:budew_asc)
    por = reprint(budew, set_name: "POR", set_number: "3", card_set: card_sets(:por))
    @deck.update!(shared: true)
    [ cards(:budew_pre), budew, por ].each { |card| @deck.deck_cards.create!(card: card, quantity: 1) }

    get deck_path(@deck)
    assert_equal [ "POR 3", "ASC 16", "PRE 4" ], printing_labels("budew_shared")

    sign_in users(:two)
    get deck_path(@deck)
    assert_equal [ "ASC 16", "POR 3", "PRE 4" ], printing_labels("budew_shared")
  end

  # "N printings" is always the count the deck plays; the catalogue's count is always "All
  # printings (N)". The owner's toggle used to print the catalogue count as "4 printings" beside a
  # public row printing "2 printings" for the same card.
  test "a count of printings says whether it counts the deck's or the catalogue's" do
    budew = cards(:budew_asc)
    reprint(budew, set_name: "POR", set_number: "3", card_set: card_sets(:por))
    reprint(budew, set_name: "TWM", set_number: "3", card_set: card_sets(:twm))
    reprint(cards(:honedge), set_name: "ASC", set_number: "99", card_set: card_sets(:asc))
    @deck.update!(shared: true)
    [ cards(:budew_pre), budew ].each { |card| @deck.deck_cards.create!(card: card, quantity: 1) }

    get deck_path(@deck)

    within_row = ->(key, &block) { assert_select("li.deck-fingerprint[data-fingerprint-key=#{key}]", &block) }
    within_row.call("budew_shared") do
      assert_select "> .deck-card-line .deck-card-set", text: "2 printings"
      assert_select "> .deck-card-line .deck-printings-toggle", text: "All printings (4)"
    end
    within_row.call("honedge_fp") do
      assert_select "> .deck-card-line .deck-card-set", text: "POR 56"
      assert_select "> .deck-card-line .deck-printings-toggle", text: "All printings (2)"
    end

    sign_in users(:two)
    get deck_path(@deck)

    assert_select ".deck-printings-toggle", count: 1
    assert_select ".deck-printings-toggle", text: "2 printings"
  end

  # The printings the deck plays, then those the member owns, are rendered with the page; the rest
  # wait behind one disclosure, fetched the first time it opens: the page renders its count and the
  # request it sends, not the sub-rows.
  test "the owner's expansion lists the deck's printings, the owned ones, then the disclosure fetching the rest" do
    budew = cards(:budew_asc)
    por = reprint(budew, set_name: "POR", set_number: "3", card_set: card_sets(:por))
    reprint(budew, set_name: "TWM", set_number: "3", card_set: card_sets(:twm))
    @user.collections.create!(card: por, quantity: 1)
    [ cards(:budew_pre), budew ].each { |card| @deck.deck_cards.create!(card: card, quantity: 1) }

    get deck_path(@deck)

    assert_equal [ "ASC 16", "PRE 4", "POR 3" ], printing_labels("budew_shared")
    assert_select "#deck-printings-budew_shared > li.deck-printing-row:nth-child(3) .deck-printing-owned",
                  text: "1 owned · 1 free"
    assert_select "#deck-printings-budew_shared > li.deck-printing-others:last-child" do
      assert_select ".deck-printings-others-toggle[aria-expanded=false][aria-controls=deck-printings-others-budew_shared]" \
                    "[data-action='disclosure#toggle deck-rows#others'][data-deck-rows-url-param=?]",
                    other_printings_api_deck_card_path(@deck, budew), text: "Other printings (1)"
      assert_select "ul#deck-printings-others-budew_shared[hidden][data-deck-rows-pending]:empty"
    end
  end

  def printing_labels(key)
    css_select("#deck-printings-#{key} > li.deck-printing-row .deck-card-set").map { |node| node.text.squish }
  end


  test "a signed-in stranger cannot see an unshared deck" do
    sign_in users(:two)

    get deck_path(@deck)

    assert_response :not_found
  end

  test "a stranger may export a shared deck but not its tournament pdf" do
    @deck.update!(shared: true)
    sign_in users(:two)

    get export_deck_path(@deck)
    assert_response :success

    get export_deck_path(@deck, style: "tournament_pdf", profile_id: 1)
    assert_response :not_found
  end

  test "edit renders the show page with the edit frame" do
    get edit_deck_path(@deck)

    assert_response :success
    assert_select "turbo-frame#deck-header form"
  end

  test "update with valid params renders the frame in display mode" do
    patch deck_path(@deck), params: { deck: { name: "Renamed", description: "New" } }

    assert_response :success
    assert_select "turbo-frame#deck-header h1", text: "Renamed"
    assert_equal "Renamed", @deck.reload.name
    assert_equal "New", @deck.description
  end

  test "update with invalid params re-renders the form with errors" do
    patch deck_path(@deck), params: { deck: { name: "" } }

    assert_response :unprocessable_entity
    assert_select "turbo-frame#deck-header form"
    assert_equal "Original", @deck.reload.name
  end

  test "destroy removes the deck and redirects to index" do
    @deck.tournament_entries.destroy_all

    assert_difference -> { Deck.count }, -1 do
      delete deck_path(@deck)
    end

    assert_redirected_to decks_path
  end

  # Deck#tournament_entries is restrict_with_error, so #destroy answers false rather than
  # raising — and an action that redirected with "Deck deleted." either way would report a
  # deletion that did not happen.
  test "destroy refuses while a participation records the deck and says how many" do
    assert_predicate @deck.tournament_entries, :any?, "sanity: the fixture deck was played at an event"

    assert_no_difference -> { Deck.count } do
      delete deck_path(@deck)
    end

    assert_redirected_to deck_path(@deck)
    assert_match(/1 tournament participation/, flash[:alert])
  end

  test "destroy cascades to deck_cards and deck_results" do
    @deck.tournament_entries.destroy_all
    @deck.deck_cards.destroy_all
    @deck.deck_results.destroy_all
    @deck.deck_cards.create!(card: cards(:honedge), quantity: 1)
    @deck.deck_results.create!(result: "win", played_at: Time.current, deck_version: deck_versions(:one))

    assert_difference [ -> { DeckCard.count }, -> { DeckResult.count } ], -1 do
      delete deck_path(@deck)
    end
  end

  # Entry uniqueness is per Play! Pokémon profile, so one deck can carry two participations in
  # one event — and "Name (date)" prints the same string for both, leaving a select whose two
  # options a user cannot tell apart.
  test "the result modal tells two participations in one event apart" do
    second = @user.tournament_entries.create!(
      tournament: tournaments(:one), deck: @deck, deck_version: deck_versions(:one),
      tournament_profile: tournament_profiles(:misty)
    )

    get deck_path(@deck)

    assert_response :success
    assert_select "option[value=?]", tournament_entries(:one).id.to_s, text: /Ash Ketchum/
    assert_select "option[value=?]", second.id.to_s, text: /Misty/
  end

  test "duplicate creates a new deck and redirects to it" do
    assert_difference -> { Deck.count }, 1 do
      post duplicate_deck_path(@deck)
    end

    new_deck = Deck.order(:id).last
    assert_redirected_to deck_path(new_deck)
    assert_equal "Copy of Original", new_deck.name
    assert_equal "Deck duplicated.", flash[:notice]
  end

  test "update persists the classification fields" do
    patch deck_path(@deck), params: { deck: {
      name: "Classified", physical: "1", tcg_live: "1",
      format: "expanded"
    } }

    assert_response :success
    @deck.reload
    assert @deck.physical?
    assert @deck.tcg_live?
    assert @deck.expanded?
  end

  # The new-deck form is where a Standard deck's anchor is actually chosen; deck_params must
  # permit it or every Standard deck created through the form would 422.
  test "create persists an explicit standard pool" do
    post decks_path, params: { deck: {
      name: "New Standard Deck", format: "standard", standard_pool_id: standard_pools(:twm_asc).id
    } }

    new_deck = Deck.order(:id).last
    assert_redirected_to deck_path(new_deck)
    assert_equal standard_pools(:twm_asc), new_deck.standard_pool
  end

  # On the show page the allocation steppers change what the badge derives from without a reload,
  # so the badge ships on every load and `deck-proxies` toggles it. It therefore has to be in the
  # markup — hidden — even for a deck that currently holds no proxy.
  test "show renders the proxies badge hidden when the deck is fully backed" do
    @deck.update!(physical: true)
    @deck.deck_cards.update_all(owned_copies: 1)

    get deck_path(@deck)

    assert_response :success
    assert_select "turbo-frame#deck-header [data-deck-proxies-target='badge'][hidden]"

    # The badge and the steppers that move it sit in different subtrees, so the relay only works if
    # the listener is registered on their common ancestor under the exact event name
    # deck_rows_controller.js dispatches (`dispatch("changed", { prefix: "deck-proxies" })`).
    assert_select ".deck-show-container[data-controller~='deck-proxies']" \
                  "[data-action*='deck-proxies:changed->deck-proxies#toggle']"
  end

  # deck_rows_controller.js is the one writer of the list: it sits on the container so that both
  # the card search's add — which it sends itself, after any write in flight — and every row's
  # button reach it, and it reads the deck total and the
  # sections through its two targets.
  test "show wires the deck rows controller to the search, the total and the sections" do
    get deck_path(@deck)

    assert_response :success
    assert_select ".deck-show-container[data-controller~='deck-rows'][data-controller~='disclosure']" \
                  "[data-action~='card-search:add->deck-rows#add']"
    assert_select "[data-action~='card-search:added->deck-rows#added']", count: 0
    assert_select ".deck-show-container[data-controller~='deck-totals']", count: 0
    assert_select ".stat-value[data-deck-rows-target=total]", text: "1"
    assert_select "div.deck-sections[data-deck-rows-target=sections] > div.deck-section[data-section-key=pokemon]" do
      assert_select "> ul.deck-card-list > li.deck-fingerprint", count: 1
      assert_select "h2 [data-section-total]", text: "1"
      assert_select "h2 [data-section-unique]", text: "1"
    end
    assert_select ".deck-show-main[data-deck-group]", count: 0
  end

  test "show renders the proxies badge visible when the deck holds a proxy" do
    @deck.update!(physical: true)

    get deck_path(@deck)

    assert_response :success
    assert_select "turbo-frame#deck-header [data-deck-proxies-target='badge']"
    assert_select "turbo-frame#deck-header [data-deck-proxies-target='badge'][hidden]", false
  end

  test "the deck page hands its javascript the key, not the id" do
    honedge = cards(:honedge)

    get deck_path(@deck)

    assert_response :success
    # A String landing in a controller that still declares `deckId: Number` coerces to NaN
    # and dies in a fetch catch, so these attributes are the JS half of the identity change
    # and nothing else in the suite reads them.
    assert_select "[data-result-modal-deck-key-value=?]", @deck.key
    assert_select "[data-card-search-url-value=?]", api_deck_cards_path(@deck)
    assert_select "[data-focus-key=qty-plus-#{honedge.id}][data-deck-rows-url-param=?]", api_deck_card_path(@deck, honedge)
    assert_select "[data-tournament-pdf-deck-key-value=?]", @deck.key
    assert_select "[data-result-modal-deck-id-value]", count: 0
    assert_select "[data-card-search-deck-key-value]", count: 0

    # The archetype form only renders in edit mode (Decks::HeaderFrame#edit_form).
    get edit_deck_path(@deck)

    assert_response :success
    assert_select "[data-archetype-picker-deck-key-value=?]", @deck.key
  end

  # Every write button carries the whole request it sends, and the browser computes nothing. A
  # stepper sends a step, never an absolute value: the server resolves it against the stored row,
  # so a stale tab cannot send a "−" that reads as an increase. Whether a step is possible at all is
  # decided here.
  test "each write button carries its request, and the impossible ones are disabled" do
    honedge = cards(:honedge)
    @deck.update!(physical: true)
    # One owned copy, already backing the deck's one Honedge: real + is at its bound.
    @deck.deck_cards.find_by!(card: honedge).update!(owned_copies: 1)

    get deck_path(@deck)

    minus = css_select("[data-focus-key=qty-minus-#{honedge.id}]").sole
    assert_equal "deck-rows#write", minus["data-action"]
    assert_equal "PATCH", minus["data-deck-rows-method-param"]
    assert_equal({ "deck_card" => { "quantity_delta" => -1 } }, JSON.parse(minus["data-deck-rows-body-param"]))
    assert minus["data-deck-rows-failure-param"].present?
    assert_nil minus["disabled"]

    plus = css_select("[data-focus-key=qty-plus-#{honedge.id}]").sole
    assert_equal({ "deck_card" => { "quantity_delta" => 1 } }, JSON.parse(plus["data-deck-rows-body-param"]))

    real_minus = css_select("[data-focus-key=real-minus-#{honedge.id}]").sole
    assert_equal({ "deck_card" => { "owned_copies_delta" => -1 } }, JSON.parse(real_minus["data-deck-rows-body-param"]))
    assert_nil real_minus["disabled"]
    real_plus = css_select("[data-focus-key=real-plus-#{honedge.id}]").sole
    assert_equal({ "deck_card" => { "owned_copies_delta" => 1 } }, JSON.parse(real_plus["data-deck-rows-body-param"]))
    assert real_plus["disabled"], "real + is at max_owned"
    assert_select ".deck-card-alloc-label", text: "1 real · 0 proxy"

    # In the set view every write asks for the set view's answer.
    get deck_path(@deck, group: "set")

    assert_select "[data-focus-key=qty-plus-#{honedge.id}][data-deck-rows-url-param=?]",
                  api_deck_card_path(@deck, honedge, group: "set")
    assert_select "[data-card-search-url-value=?]", api_deck_cards_path(@deck, group: "set")
  end

  # The deck list has no such steppers, so it keeps a plain server-rendered badge — no hidden
  # element to toggle, no target attribute on the dozens of decks it renders.
  test "index omits the proxies badge entirely for a fully backed deck" do
    @deck.update!(physical: true)
    @deck.deck_cards.update_all(owned_copies: 1)

    get decks_path

    assert_response :success
    assert_select "#deck-#{@deck.id} [data-deck-proxies-target='badge']", false
    assert_select "#deck-#{@deck.id} .badge-warning", false
  end

  test "index filters decks by format" do
    @deck.update!(format: "expanded")
    other = @user.decks.create!(name: "Std deck", format: "standard", standard_pool: standard_pools(:twm_por))

    get decks_path(format: "expanded")

    assert_response :success
    assert_select "#deck-#{@deck.id}"
    assert_select "#deck-#{other.id}", false
  end

  test "index filters decks by support and proxies" do
    @deck.update!(physical: true)
    # The fixture deck_card is backed off, so the proxy this filter must catch is the one below and
    # nothing else — otherwise the test would pass against a scope that ignores owned_copies.
    @deck.deck_cards.update_all(owned_copies: 1)
    @deck.deck_cards.create!(card: cards(:trainer_card), quantity: 2, owned_copies: 1)
    live = @user.decks.create!(name: "Live deck", tcg_live: true, standard_pool: standard_pools(:twm_por))

    get decks_path(support: "physical", proxies: "with")

    assert_response :success
    assert_select "#deck-#{@deck.id}"
    assert_select "#deck-#{live.id}", false
  end

  # The "without" half is not the complement of a stored flag any more but of a subquery, so it
  # gets its own coverage: a fully-backed physical deck and a TCG Live deck both belong here.
  test "index filters decks without proxies" do
    @deck.update!(physical: true)
    @deck.deck_cards.create!(card: cards(:trainer_card), quantity: 2, owned_copies: 1)
    backed = @user.decks.create!(name: "Backed deck", physical: true, standard_pool: standard_pools(:twm_por))
    backed.deck_cards.create!(card: cards(:honedge), quantity: 1, owned_copies: 1)
    # Unbacked cards on purpose: a TCG Live deck's cards always sit at owned_copies 0, so this is
    # what a scope missing its `physical` half would wrongly file under "with proxies".
    live = @user.decks.create!(name: "Live deck", tcg_live: true, standard_pool: standard_pools(:twm_por))
    live.deck_cards.create!(card: cards(:doublade), quantity: 2)

    get decks_path(proxies: "without")

    assert_response :success
    assert_select "#deck-#{backed.id}"
    assert_select "#deck-#{live.id}"
    assert_select "#deck-#{@deck.id}", false
  end

  test "index filters decks by primary Pokémon" do
    @deck.update!(archetype: archetypes(:budew_ogerpon))
    other = @user.decks.create!(name: "No archetype", standard_pool: standard_pools(:twm_por))

    get decks_path(primary: cards(:budew_pre).id)

    assert_response :success
    assert_select "#deck-#{@deck.id}"
    assert_select "#deck-#{other.id}", false
  end

  test "index filters decks by secondary Pokémon" do
    @deck.update!(archetype: archetypes(:budew_ogerpon))
    other = @user.decks.create!(name: "Primary only", archetype: archetypes(:ogerpon), standard_pool: standard_pools(:twm_por))

    get decks_path(secondary: cards(:teal_mask_ogerpon_ex).id)

    assert_response :success
    assert_select "#deck-#{@deck.id}"
    assert_select "#deck-#{other.id}", false
  end

  test "compare renders a comparison of the selected decks" do
    other = @user.decks.create!(name: "Other", standard_pool: standard_pools(:twm_por))
    @deck.deck_cards.create!(card: cards(:teal_mask_ogerpon_ex), quantity: 2)
    other.deck_cards.create!(card: cards(:teal_mask_ogerpon_ex), quantity: 1)

    get compare_decks_path(ids: [ @deck.key, other.key ])

    assert_response :success
    assert_select ".deck-compare-table"
    assert_select ".deck-compare-table thead th", text: "Original"
  end

  test "compare prints the differing copies beside each total and marks the uniform groups" do
    other = @user.decks.create!(name: "Other", standard_pool: standard_pools(:twm_por))
    # decks(:one) already holds one Honedge, which `other` matches: a whole uniform group.
    other.deck_cards.create!(card: cards(:honedge), quantity: 1)
    @deck.deck_cards.create!(card: cards(:trainer_card), quantity: 4)
    other.deck_cards.create!(card: cards(:trainer_card), quantity: 2)

    get compare_decks_path(ids: [ @deck.key, other.key ])

    assert_response :success
    # Nothing filtered until the reader asks for it.
    assert_select ".deck-compare-container.is-diff-only", false
    assert_select ".deck-compare-toggle input[checked]", false

    # Pokémon is the uniform group; Trainer is not, so only one tbody may carry the class.
    assert_select "tbody.is-uniform", 1
    assert_select "tbody.is-uniform .deck-compare-group-header th", text: "Pokémon"

    # Deck sizes stay whole (5 and 3) and the diff counts sit beside them (4 and 2).
    assert_select ".deck-compare-total td", text: /\A5\s+\(4\)\z/
    assert_select ".deck-compare-total td", text: /\A3\s+\(2\)\z/

    # The group they agree on prints no second figure at all, so the four in the page are the
    # two Trainer subtotals and the two totals.
    assert_select "tbody.is-uniform .deck-compare-diff-count", false
    assert_select ".deck-compare-diff-count", 4

    # And the parentheses are explained in words: the cells' `title` reaches neither touch nor
    # keyboard, and the table's own header row is deck names.
    assert_select ".deck-compare-toggle-hint", text: /parentheses/i
  end

  test "compare honours diff=1 so a shared link arrives filtered" do
    other = @user.decks.create!(name: "Other", standard_pool: standard_pools(:twm_por))
    other.deck_cards.create!(card: cards(:honedge), quantity: 1)

    get compare_decks_path(ids: [ @deck.key, other.key ], diff: "1")

    assert_response :success
    assert_select ".deck-compare-container.is-diff-only"
    assert_select ".deck-compare-toggle input[checked]"
  end

  test "compare offers the identical-decks message only when nothing differs" do
    other = @user.decks.create!(name: "Other", standard_pool: standard_pools(:twm_por))
    other.deck_cards.create!(card: cards(:honedge), quantity: 1)

    get compare_decks_path(ids: [ @deck.key, other.key ])
    assert_select ".deck-compare-no-diff"

    other.deck_cards.find_by!(card: cards(:honedge)).update!(quantity: 2)

    get compare_decks_path(ids: [ @deck.key, other.key ])
    assert_select ".deck-compare-no-diff", false
  end

  test "compare redirects when fewer than two decks are selected" do
    get compare_decks_path(ids: [ @deck.key ])

    assert_redirected_to decks_path
  end

  # A deck another member has not shared is "no longer available", exactly as an unknown key is,
  # and with one deck left there is nothing to compare: back to the listing, saying so, with the
  # dropped key handed to the compare bar to prune from the stored selection.
  test "compare drops a deck another member has not shared, and redirects when one deck is left" do
    get compare_decks_path(ids: [ @deck.key, decks(:two).key ])

    assert_redirected_to decks_path
    assert_equal "One of the decks you picked is no longer available. Pick at least two decks to compare.", flash[:alert]
    assert_equal [ decks(:two).key ], flash[:compare_gone]

    follow_redirect!
    assert_select ".deck-compare-bar"
    assert_select "[data-deck-compare-gone=?]", [ decks(:two).key ].to_json
  end

  # The bug this replaced: a deck deleted or unshared after it was picked stays in the browser's
  # selection, and failing the whole page made Compare fail on every click.
  test "compare leaves out the decks that are gone and compares the rest" do
    field_list = decks(:field_list)
    gone = [ decks(:two).key, "deleted-deck-key" ]

    get compare_decks_path(ids: [ @deck.key, gone.first, field_list.key, gone.last ])

    assert_response :success
    assert_select ".deck-compare-table thead th a", count: 2
    assert_select ".flash-alert", text: "2 of the decks you picked are no longer available. The others are compared below."
    assert_select "[data-controller=deck-compare][data-deck-compare-gone=?]", gone.to_json
  end

  test "a complete comparison carries no pruning list" do
    get compare_decks_path(ids: [ @deck.key, decks(:field_list).key ])

    assert_response :success
    assert_select "[data-deck-compare-gone]", count: 0
    assert_nil flash[:alert]
  end

  test "compare redirects when more than four decks are named" do
    keys = 5.times.map { |i| @user.decks.create!(name: "Deck #{i}", standard_pool: standard_pools(:twm_por)).key }

    get compare_decks_path(ids: keys)

    assert_redirected_to decks_path
  end

  # `?ids=x` and `?ids[a]=b` are not lists. On a public action either one reaching `.map` or
  # `Array()` was a 500 for any bot that tried the shape.
  test "compare redirects on an ids parameter that is not a list" do
    get compare_decks_path, params: { ids: @deck.key }
    assert_redirected_to decks_path

    get "#{compare_decks_path}?ids[a]=#{@deck.key}&ids[b]=#{decks(:field_list).key}"
    assert_redirected_to decks_path
  end

  # The comparison this feature is for: the member's own private list beside somebody else's
  # shared deck and a tournament field list, in the order the reader picked them.
  test "compare mixes the reader's own deck with shared decks of others" do
    theirs = decks(:two)
    theirs.update!(user: users(:two), shared: true, name: "Their list")
    field_list = decks(:field_list)
    @deck.update!(name: "My list")

    get compare_decks_path(ids: [ field_list.key, @deck.key, theirs.key ])

    assert_response :success
    assert_select ".deck-compare-table thead th a", count: 3
    assert_select ".deck-compare-table thead th:nth-child(2) a", text: field_list.name
    assert_select ".deck-compare-table thead th:nth-child(3) a", text: "My list"
    assert_select ".deck-compare-table thead th:nth-child(4) a", text: "Their list"
    assert_select ".deck-compare-header a[href=?]", decks_path, text: "Back to Decks"
  end

  test "a visitor compares two shared decks and is pointed back at the shared listing" do
    sign_out @user
    @deck.update!(shared: true)

    get compare_decks_path(ids: [ @deck.key, decks(:field_list).key ])

    assert_response :success
    assert_select ".deck-compare-table thead th a", count: 2
    assert_select ".deck-compare-header a[href=?]", shared_decks_path, text: "Back to shared decks"
  end

  test "a visitor naming fewer than two decks is sent to the shared listing, not to sign in" do
    sign_out @user

    get compare_decks_path(ids: [ decks(:field_list).key ])

    assert_redirected_to shared_decks_path
  end

  # Five decks are in the database, and only the two named may cost anything: the lookup is keyed
  # on the named keys and the cards preloaded, whatever the columns hold.
  test "compare costs the same for two decks and for four" do
    field_list = decks(:field_list)
    theirs = decks(:two)
    theirs.update!(user: users(:two), shared: true)
    extra = @user.decks.create!(name: "Extra", standard_pool: standard_pools(:twm_por))
    [ @deck, field_list, theirs, extra ].each do |deck|
      deck.deck_cards.create!(card: cards(:teal_mask_ogerpon_ex), quantity: 1) unless deck.deck_cards.exists?
    end

    # Warmed first: the session's user is loaded on whichever request comes first, which would
    # otherwise be charged to the two-deck measurement alone.
    get compare_decks_path(ids: [ @deck.key, field_list.key ])
    two = count_queries { get compare_decks_path(ids: [ @deck.key, field_list.key ]) }
    four = count_queries { get compare_decks_path(ids: [ @deck.key, field_list.key, theirs.key, extra.key ]) }

    assert_equal two, four
  end

  test "the compare checkbox carries the key" do
    get decks_path

    assert_response :success
    assert_select ".deck-compare-checkbox[value=?]", @deck.key
  end

  test "update assigns an archetype to the deck" do
    patch deck_path(@deck), params: { deck: { name: "Tagged", archetype_id: archetypes(:ogerpon).id } }

    assert_response :success
    assert_equal archetypes(:ogerpon), @deck.reload.archetype
  end

  test "matchups groups the user's decks by archetype" do
    @deck.update!(archetype: archetypes(:ogerpon))
    @deck.deck_results.destroy_all
    @deck.deck_results.create!(result: "win", played_at: Time.current, deck_version: deck_versions(:one))

    get matchups_decks_path

    assert_response :success
    assert_select "h2", text: archetypes(:ogerpon).name
  end

  test "cannot edit another user's deck" do
    get edit_deck_path(decks(:two))

    assert_response :not_found
  end

  test "cannot destroy another user's deck" do
    assert_no_difference -> { Deck.count } do
      delete deck_path(decks(:two))
    end

    assert_response :not_found
  end

  test "cannot duplicate another user's deck" do
    assert_no_difference -> { Deck.count } do
      post duplicate_deck_path(decks(:two))
    end

    assert_response :not_found
  end

  # `Deck.count` alone would hold whichever member got the copy — a Duplicator still creating it
  # under the source's owner passes that. Both owners' counts are what discriminate.
  test "a member copies another member's shared deck into their own decks" do
    source = decks(:two)
    source.update!(shared: true, name: "Their list")

    assert_difference -> { @user.decks.count }, 1 do
      assert_no_difference -> { source.user.decks.count } do
        post duplicate_deck_path(source)
      end
    end

    copy = @user.decks.order(:id).last
    assert_redirected_to deck_path(copy)
    assert_equal "Their list", copy.name
    refute_predicate copy, :shared?
    assert_equal "Deck copied to your decks.", flash[:notice]
  end

  test "a member copies a tournament field list into their own decks" do
    field_list = decks(:field_list)

    assert_difference -> { @user.decks.count }, 1 do
      post duplicate_deck_path(field_list)
    end

    copy = @user.decks.order(:id).last
    assert_redirected_to deck_path(copy)
    assert_equal field_list.name, copy.name
  end

  test "a signed-in reader of a shared deck is offered the copy, inside the actions bar" do
    source = decks(:two)
    source.update!(shared: true)

    get deck_path(source)

    assert_select ".deck-actions-bar form[action=?][method=post]", duplicate_deck_path(source), count: 1
  end

  # Keyed on the form, not on the label: a renamed button would otherwise pass this.
  test "a visitor reading a shared deck is not offered the copy" do
    sign_out @user

    get deck_path(decks(:field_list))

    assert_response :success
    assert_select "form[action=?]", duplicate_deck_path(decks(:field_list)), count: 0
  end

  # "Compare with…" lists the reader's own decks, each a link to the comparison with this deck in
  # the first column. Keyed on the href, not the label.
  test "a signed-in reader of a shared deck may compare it with each of their own decks" do
    source = decks(:two)
    source.update!(shared: true)
    other = @user.decks.create!(name: "Second", standard_pool: standard_pools(:twm_por))

    get deck_path(source)

    assert_select ".deck-actions-bar .dropdown-menu a[href=?]", compare_decks_path(ids: [ source.key, @deck.key ])
    assert_select ".deck-actions-bar .dropdown-menu a[href=?]", compare_decks_path(ids: [ source.key, other.key ]), text: "Second"
    assert_select ".deck-compare-toggle-deck[data-deck-key=?]", source.key
  end

  # A visitor has no decks of their own to offer, so no menu — but the deck still goes into the
  # selection the listings' compare bar carries.
  test "a visitor reading a shared deck may add it to a comparison" do
    sign_out @user
    field_list = decks(:field_list)

    get deck_path(field_list)

    assert_response :success
    assert_select "a[href^=?]", compare_decks_path, count: 0
    assert_select "[data-controller~=deck-compare] .deck-compare-toggle-deck[data-deck-key=?]", field_list.key
    assert_select "[data-controller~=deck-compare] .deck-compare-bar"
  end

  test "tournament_pdf export returns a PDF" do
    profile = tournament_profiles(:ash)
    @deck.deck_cards.create!(card: cards(:trainer_card), quantity: 1)

    get export_deck_path(@deck, style: "tournament_pdf", profile_id: profile.id)

    assert_response :success
    assert_equal "application/pdf", response.media_type
    assert @deck.name.parameterize.present?
    assert_match(/decklist\.pdf/, response.headers["Content-Disposition"])
    assert response.body.start_with?("%PDF")
  end

  test "tournament_pdf export rejects another user's profile" do
    other_profile = tournament_profiles(:giovanni)

    get export_deck_path(@deck, style: "tournament_pdf", profile_id: other_profile.id)

    assert_response :not_found
  end

  test "index filters decks by name" do
    @deck.update!(name: "Ogerpon Toolbox")
    other = @user.decks.create!(name: "Charizard Pidgeot", standard_pool: standard_pools(:twm_por))

    get decks_path(q: "ogerpon")

    assert_response :success
    assert_select "#decks-grid", text: /Ogerpon Toolbox/
    assert_select "#decks-grid", text: /Charizard Pidgeot/, count: 0
    assert_not_nil other
  end

  test "index finds a deck through its archetype" do
    @deck.update!(name: "Tuesday List", archetype: archetypes(:ogerpon))

    get decks_path(q: "ogerpon")

    assert_response :success
    assert_select "#decks-grid", text: /Tuesday List/
  end

  test "index ignores a blank q" do
    @deck.update!(name: "Ogerpon Toolbox")

    get decks_path(q: "   ")

    assert_response :success
    assert_select "#decks-grid", text: /Ogerpon Toolbox/
  end

  test "index keeps the query in the search field" do
    get decks_path(q: "ogerpon")

    assert_select "form.deck-filters input[name=q][value=ogerpon]"
  end

  # The filter form targets this frame (instead of a full-page visit) so the search field
  # survives the live-filtering debounce — see Decks::IndexView::FRAME_ID.
  test "index wraps the deck grid in a turbo frame the filter form targets" do
    get decks_path

    assert_response :success
    assert_select "turbo-frame#deck_results #decks-grid"
    assert_select "form.deck-filters[data-turbo-frame=deck_results][data-turbo-action=replace]"
  end

  # The spotlight renders "See all N decks" from Search::Global; this page must then show N.
  test "index shows exactly as many decks as the spotlight's total promises" do
    @deck.update!(name: "Ogerpon Toolbox")
    @user.decks.create!(name: "Ogerpon Build", standard_pool: standard_pools(:twm_por))

    get decks_path(q: "ogerpon")

    assert_response :success
    assert_equal Search::Global.call(user: @user, query: "ogerpon").deck_total,
      css_select("#decks-grid .deck-item").size
  end

  test "a q request renders the matching decks inside the turbo frame" do
    @deck.update!(name: "Ogerpon Toolbox")
    other = @user.decks.create!(name: "Charizard Pidgeot", standard_pool: standard_pools(:twm_por))

    get decks_path(q: "ogerpon")

    assert_response :success
    assert_select "turbo-frame#deck_results #deck-#{@deck.id}"
    assert_select "turbo-frame#deck_results #deck-#{other.id}", false
  end

  # Turbo keeps #deck_results and discards the rest of the response, so the import banner and the
  # filter bar's two option lists must not be queried for a keystroke.
  test "a frame request skips the queries that only feed the page outside the frame" do
    get decks_path # warm the session: the first request of a test also loads the Devise user

    page = count_queries { get decks_path }
    frame = count_queries { get decks_path, headers: { "Turbo-Frame" => "deck_results" } }

    assert_response :success
    assert_operator frame, :<, page,
      "a frame request costs as much as the whole page: #{frame} vs #{page}"
  end

  test "a frame request still renders the filtered grid" do
    @deck.update!(name: "Ogerpon Toolbox")
    other = @user.decks.create!(name: "Charizard Pidgeot", standard_pool: standard_pools(:twm_por))

    get decks_path(q: "ogerpon"), headers: { "Turbo-Frame" => "deck_results" }

    assert_response :success
    assert_select "turbo-frame#deck_results #deck-#{@deck.id}"
    assert_select "turbo-frame#deck_results #deck-#{other.id}", false
  end

  # The filter bar renders outside deck_results, so live filtering never re-renders it: the link
  # ships in both states and the card-filter controller flips `hidden` as the fields change.
  test "index renders the Clear link hidden when no filter is set" do
    get decks_path

    assert_select "form.deck-filters a[data-card-filter-target=clear][hidden]"
  end

  test "index renders the Clear link visible when a filter is set" do
    get decks_path(q: "ogerpon")

    assert_select "form.deck-filters a[data-card-filter-target=clear]"
    assert_select "form.deck-filters a[data-card-filter-target=clear][hidden]", count: 0
  end

  # The deck show page ran one Availability lookup per deck card, with
  # excluding_deck set, so its cost grew with the decklist.
  test "show issues a constant number of queries regardless of decklist size" do
    deck = @user.decks.create!(name: "Physical", physical: true, standard_pool: standard_pools(:twm_por))
    @user.collections.find_or_create_by!(card: cards(:honedge)) { |c| c.quantity = 0 }.update!(quantity: 4)
    deck.deck_cards.create!(card: cards(:honedge), quantity: 2, owned_copies: 2)
    # Pins a branch across the two measurements: Decks::FingerprintStates looks reprints up only
    # when a card on the page carries a fingerprint — and the cards the decklist grows by do carry
    # one. Without it, a measurement that crossed that branch would report a growth that is not an
    # N+1.
    deck.deck_cards.create!(card: cards(:budew_asc), quantity: 1)

    get deck_path(deck) # warm the session: the first request of a test also loads the Devise user

    small = count_queries { get deck_path(deck) }

    grow_collection(@user).each { |card| deck.deck_cards.create!(card: card, quantity: 2, owned_copies: 1) }

    large = count_queries { get deck_path(deck) }

    assert_response :success
    assert_equal small, large, "query count grew with the decklist: #{small} -> #{large}"
  end

  # B7: an expanded row renders the printings the member owns outside the deck — each naming its
  # set and reading its availability — and leaves the rest to be fetched when opened, rendering only
  # their count, which FingerprintStates already reads. Every reprint here sits in a set of its own
  # and half of them are owned, so a per-printing read of `card_set` or of the collection would issue
  # distinct SQL per row, which the query cache cannot hide. The literal is what the page cost when
  # it still rendered every one of them: fetching the unowned ones later must not have moved it.
  test "show costs the same however many printings outside the deck its rows expand into" do
    deck = @user.decks.create!(name: "Reprinted", physical: true, standard_pool: standard_pools(:twm_por))
    index = 0
    add_reprinted = lambda do |card|
      deck.deck_cards.create!(card: card, quantity: 1)
      2.times do |owned|
        index += 1
        set = CardSet.create!(code: "RP#{index}", name: "Reprint #{index}", release_date: Date.new(2020, 1, index))
        twin = reprint(card, set_name: set.code, set_number: index.to_s, card_set: set)
        @user.collections.create!(card: twin, quantity: 1) if owned.zero?
      end
    end

    add_reprinted.call(cards(:honedge))
    get deck_path(deck)
    small = count_queries { get deck_path(deck) }

    %i[doublade froakie_cri].each { |name| add_reprinted.call(cards(name)) }
    large = count_queries { get deck_path(deck) }

    assert_response :success
    # One per owned printing outside the deck — never on the three in-deck printings, nor on the
    # three nobody owns, which the page does not render.
    assert_select ".deck-printing-owned", count: 3
    assert_select ".deck-printing-row", count: 3
    assert_select ".deck-printings-others-toggle", text: "Other printings (1)", count: 3
    assert_equal 15, small
    assert_equal small, large, "query count grew with the printings outside the deck: #{small} -> #{large}"
  end

  # The visitor path — public_show — was measured by nothing at all, which is how it came to
  # preload neither :archetype nor its two member cards while both deck-size tests above passed:
  # they sign a user in and therefore only ever exercise owner_show.
  #
  # A literal, not a small == large comparison, and that is the point: a comparison cannot see the
  # constant cost the preview payload adds (the archetype and its two cards), and it cannot see the
  # pokemon_subtype reads at all while every fixture card leaves that column NULL. So the cards
  # below get *distinct* subtypes — rows sharing an id issue identical SQL, which the per-request
  # query cache serves and count_queries does not count — and real image_urls, so the payload
  # actually resolves artwork instead of returning early on a blank.
  test "the visitor's deck page costs a fixed number of queries" do
    deck = @user.decks.create!(name: "Public", shared: true, standard_pool: standard_pools(:twm_por))
    # Two *different* subtype fixtures, not one shared: rows with the same id issue identical SQL,
    # which the query cache serves and count_queries never sees.
    [ [ cards(:doublade), :pokemon_ex ], [ cards(:budew_asc), :pokemon_v ] ].each do |card, subtype|
      card.update!(image_url: "https://example.test/#{card.id}.png",
                   pokemon_subtype: pokemon_subtypes(subtype))
      deck.deck_cards.create!(card: card, quantity: 2)
    end
    # Budew in a second printing, so the page renders a row that expands into two: the public
    # rows are built by Decks::FingerprintStates.deck_only, which must read nothing.
    deck.deck_cards.create!(card: cards(:budew_pre), quantity: 1)

    sign_out :user
    get deck_path(deck) # warm anything the first request of a test loads once

    # 7, measured. Lower than the 9 this path cost before the change, which reads backwards until
    # you see why: the payload needs the archetype, its two member cards and the pool's two
    # bounds, and preloading those replaced lazy reads the page was already making one at a time.
    # A feature that pays for itself is unusual enough to be worth the sentence.
    assert_equal 7, count_queries { get deck_path(deck) },
      "the visitor's deck page moved off its pinned cost"
    assert_response :success
    assert_select "meta[property='og:image']", 1
  end

  # The result modal's tournament picker prints TournamentEntry#picker_label, which reads the
  # event *and* the Play! Pokémon profile — so the page has to preload both. Each participation
  # gets an event and a profile of its own on purpose: rows sharing an id issue identical SQL,
  # which the per-request query cache serves and count_queries does not count.
  test "show issues a constant number of queries regardless of how many participations" do
    get deck_path(@deck) # warm the session: the first request of a test also loads the Devise user

    small = count_queries { get deck_path(@deck) }

    3.times { |i| participation_of_its_own(@deck, i) }

    large = count_queries { get deck_path(@deck) }

    assert_response :success
    assert_equal small, large, "query count grew with the participation count: #{small} -> #{large}"
  end

  # The format badge names the deck's Standard pool, and StandardPool#name reads both of  # The format badge names the deck's Standard pool, and StandardPool#name reads both of
  # the pool's card-set bounds — so an unpreloaded index cost three extra queries per
  # Standard deck. Each deck gets a pool of its own on purpose: decks sharing a pool id
  # issue identical SQL, which the per-request query cache serves and count_queries does
  # not count, hiding the very N+1 this guards.
  test "index issues a constant number of queries regardless of how many decks" do
    2.times { |i| @user.decks.create!(name: "Extra #{i}", standard_pool: pool_of_its_own(i)) }

    get decks_path # warm the session: the first request of a test also loads the Devise user

    small = count_queries { get decks_path }

    (2..7).each { |i| @user.decks.create!(name: "Extra #{i}", standard_pool: pool_of_its_own(i)) }

    large = count_queries { get decks_path }

    assert_response :success
    assert_equal small, large, "query count grew with the deck count: #{small} -> #{large}"
  end

  test "the new deck form offers the standard pools, current one selected" do
    get new_deck_path

    assert_response :success
    assert_match "TWM-POR", response.body
    assert_match "TWM-ASC", response.body
  end

  # There is nothing to be stale about on a creation form — a new deck has no
  # anchor yet to compare against StandardPool.current.
  test "the new deck form shows no stale-anchor notice" do
    get new_deck_path

    assert_response :success
    assert_select ".standard-pool-notice", count: 0
  end

  # A rejected create re-renders :new with an unsaved Deck that already carries
  # whatever standard_pool_id was submitted — unlike a bare `get new_deck_path`,
  # this record is not anchor-less, so it is the one real path that isolates the
  # "never on a creation form" guard from the "no anchor at all" guard: without
  # the persisted? check, this deck would get nagged about a pool choice it
  # hasn't even saved yet.
  test "a rejected new deck is not nagged about its unsaved pool choice" do
    post decks_path, params: {
      deck: { name: "", format: "standard", standard_pool_id: standard_pools(:twm_asc).id }
    }

    assert_response :unprocessable_entity
    assert_select ".standard-pool-notice", count: 0
  end

  # Pinned means pinned: nothing moves the anchor on its own, so the only way a
  # user learns a newer Standard exists is being told while editing.
  #
  # ClassificationFields only renders inside the header's edit form, which the
  # show action never puts on the page (@editing is false there) — only the
  # edit action does (@editing is true, rendering the :show template). Hence
  # edit_deck_path, not deck_path.
  test "editing a deck anchored to an older pool invites an update" do
    decks(:one).update!(format: "standard", standard_pool: standard_pools(:twm_asc))

    get edit_deck_path(decks(:one))

    assert_response :success
    assert_match "TWM-ASC", response.body
    assert_match "TWM-POR", response.body
    assert_match "released since", response.body
  end

  test "a deck on the current pool is not nagged" do
    decks(:one).update!(format: "standard", standard_pool: StandardPool.current)

    get edit_deck_path(decks(:one))

    assert_response :success
    assert_no_match "released since", response.body
  end

  # Isolates the "no anchor at all" guard from the "new record" guard: this deck
  # is persisted (so @record.persisted? does not block it), it just has no
  # standard_pool. Fixtures always ship with one, and the model validates its
  # presence on a standard-format deck, so the only way to reach this state is
  # to bypass validation the way the rest of the suite does (e.g.
  # test/models/card_test.rb's save(validate: false)) — it is the pre-backfill
  # state a real row could be left in, not something the form can produce.
  test "a persisted deck with no anchor yet is not nagged" do
    deck = decks(:one)
    deck.format = "standard"
    deck.standard_pool = nil
    deck.save(validate: false)

    get edit_deck_path(deck)

    assert_response :success
    assert_select ".standard-pool-notice", count: 0
  end

  test "the shared index lists other people's shared decks to a visitor" do
    sign_out @user # this file's setup signs in; a visitor is the point here
    theirs = decks(:two)
    theirs.update!(user: users(:two), shared: true, name: "Theirs")

    get shared_decks_path

    assert_response :success
    assert_select ".deck-item-link h2", text: "Theirs"
    assert_select "a[href=?]", deck_path(@deck), count: 0
    # Same live-filter wiring as Decks::IndexView#search_input: without the debounce action,
    # typing here does nothing until Enter, unlike the sibling page this one is meant to match.
    assert_select "input[name=q][data-action=?]", "input->card-filter#debounce"
  end

  test "the shared index shows no collection-derived filter and nothing owner-only on a row" do
    theirs = decks(:two)
    theirs.update!(user: users(:two), shared: true, physical: true)
    theirs.deck_cards.create!(card: cards(:honedge), quantity: 2, owned_copies: 0)
    # Five decided results at 100% is what makes `hot?` true — and the foil flag it renders is
    # the win rate, i.e. the record decision 3 keeps private.
    5.times { theirs.deck_results.create!(result: "win", deck_version: deck_versions(:two)) }

    get shared_decks_path

    assert_response :success
    assert_select "select[name=proxies]", count: 0
    assert_select "select[name=support]", count: 0
    assert_select ".deck-badges .badge", text: "Proxies", count: 0
    assert_select ".deck-badges .badge", text: "Physical", count: 0
    assert_select ".deck-item-actions", count: 0
    assert_select ".deck-hot-flag", count: 0
    assert_select ".deck-item.is-foil", count: 0
    # The compare checkbox stays: a comparison prints decklists, which this page already shows.
    # It needs the controller and the bar around it, or it is a live control that does nothing.
    assert_select ".deck-compare-checkbox[value=?][data-deck-name]", theirs.key
    assert_select "[data-controller~=deck-compare] .deck-compare-bar"
  end

  # Decks::PublicBadges passed no href at all while /archetypes was a sign-in wall, and nothing
  # asked for it. A visitor reading someone else's shared deck can now follow the tag to the
  # report behind it.
  test "a visitor's shared deck links its archetype badge to the report" do
    sign_out @user
    theirs = decks(:two)
    theirs.update!(user: users(:two), shared: true, archetype: archetypes(:ogerpon))

    get deck_path(theirs)

    assert_response :success
    assert_select ".deck-badges a[href=?]", "/archetypes/teal-mask-ogerpon-ex"
  end

  test "the shared index's archetype filter comes from the shared decks, not from mine" do
    theirs = decks(:two)
    # Fixtures are `ogerpon` and `budew_ogerpon` (test/fixtures/archetypes.yml); there is no :one.
    theirs.update!(user: users(:two), shared: true, archetype: archetypes(:ogerpon))

    get shared_decks_path

    assert_response :success
    assert_select "select[name=primary] option[value=?]", archetypes(:ogerpon).primary_card_id.to_s
  end

  test "a filter keystroke on the shared index asks for the grid alone" do
    sign_out @user
    theirs = decks(:two)
    theirs.update!(user: users(:two), shared: true, archetype: archetypes(:ogerpon), name: "Theirs")

    sql = capture_queries do
      get shared_decks_path, headers: { "Turbo-Frame" => Decks::SharedIndexView::FRAME_ID }
    end

    assert_response :success
    assert_select "turbo-frame[id=?] .decks-grid .deck-item", Decks::SharedIndexView::FRAME_ID
    # The filter bar sits outside the frame, so Turbo throws it away — which means the query
    # that fills its archetype select should not have run. Same short-circuit as
    # DecksController#index, on the endpoint a debounced field fires per keystroke.
    assert_select "select[name=primary]", count: 0
    assert_empty sql.grep(/"archetypes"\."primary_card_id" FROM "archetypes"/),
      "expected the archetype filter options not to be built for a frame request"
  end

  test "the shared index loads its page of decks once" do
    sign_out @user
    decks(:two).update!(user: users(:two), shared: true)

    sql = capture_queries { get shared_decks_path }

    assert_response :success
    # `any?` on an unloaded relation is a SELECT 1 … LIMIT 1 beside the page query that
    # immediately follows it.
    assert_empty sql.grep(/SELECT 1 AS one/),
      "expected no existence probe beside the page query"
  end

  test "sharing a deck flips the flag and re-renders the modal with the link" do
    patch share_deck_path(@deck), params: { shared: "1" }, as: :turbo_stream

    assert_response :success
    assert_predicate @deck.reload, :shared?
    assert_match deck_url(@deck), response.body
  end

  test "unsharing takes the deck off the shared index without changing its key" do
    @deck.update!(shared: true)
    key = @deck.key

    patch share_deck_path(@deck), params: { shared: "0" }, as: :turbo_stream

    assert_response :success
    refute_predicate @deck.reload, :shared?
    assert_equal key, @deck.key
  end

  test "unsharing with the parameter missing altogether still unshares" do
    # What a bare check_box_tag posts when unchecked: nothing. Without the hidden "0" field
    # (and the `|| false` behind it) this is update!(shared: nil) against a NOT NULL column.
    @deck.update!(shared: true)

    patch share_deck_path(@deck), params: {}, as: :turbo_stream

    assert_response :success
    refute_predicate @deck.reload, :shared?
  end

  test "the share response re-renders the frame, not a second dialog" do
    patch share_deck_path(@deck), params: { shared: "1" }, as: :turbo_stream

    assert_response :success
    # A dialog inside the stream would nest a closed <dialog> into the open one and blank it.
    assert_select "turbo-stream[action=replace][target=?]", Decks::ShareFrame::FRAME_ID
    assert_select "turbo-stream dialog", count: 0
    assert_select "turbo-stream turbo-frame[id=?]", Decks::ShareFrame::FRAME_ID
  end

  test "a stranger cannot share somebody else's deck" do
    sign_in users(:two)

    patch share_deck_path(@deck), params: { shared: "1" }, as: :turbo_stream

    assert_response :not_found
    refute_predicate @deck.reload, :shared?
  end

  test "the Shared badge appears on the owner's page only once the deck is shared" do
    @deck.update!(shared: true)

    get deck_path(@deck)

    assert_response :success
    assert_select ".deck-badges .badge", text: "Shared"

    @deck.update!(shared: false)

    get deck_path(@deck)

    assert_response :success
    assert_select ".deck-badges .badge", text: "Shared", count: 0
  end

  # #208. The owner of a physical deck gets a wishlist netted of the copies they already back.
  test "the missing-copies Cardmarket export asks the owner only for what they still have to buy" do
    @deck.update!(physical: true)
    @deck.deck_cards.destroy_all
    @deck.deck_cards.create!(card: cards(:trainer_card), quantity: 4, owned_copies: 1)

    get export_deck_path(@deck, style: "cardmarket_missing")

    assert_response :success
    assert_equal({ "text" => "3x Boss's Orders\n" }, response.parsed_body)

    # The whole-deck item stays whole for the owner too — buying a second copy of the deck.
    get export_deck_path(@deck, style: "cardmarket")
    assert_equal({ "text" => "4x Boss's Orders\n" }, response.parsed_body)
  end

  test "the missing-copies Cardmarket export says there is nothing to buy instead of copying nothing" do
    @deck.update!(physical: true)
    @deck.deck_cards.destroy_all
    @deck.deck_cards.create!(card: cards(:trainer_card), quantity: 2, owned_copies: 2)

    get export_deck_path(@deck, style: "cardmarket_missing")

    assert_response :success
    assert_equal({ "text" => "", "notice" => Decks::CardmarketExporter::NOTHING_TO_BUY }, response.parsed_body)
  end

  # owned_copies is collection data, the reason Decks::PublicBadges hides the Proxies badge, and
  # netting the owner's collection off a visitor's shopping list would be wrong anyway.
  test "a stranger gets the whole Cardmarket wishlist of a shared physical deck and never the netted one" do
    @deck.update!(shared: true, physical: true)
    @deck.deck_cards.destroy_all
    @deck.deck_cards.create!(card: cards(:trainer_card), quantity: 4, owned_copies: 3)
    sign_in users(:two)

    get export_deck_path(@deck, style: "cardmarket_missing")
    assert_response :not_found

    get export_deck_path(@deck, style: "cardmarket")
    assert_response :success
    assert_equal({ "text" => "4x Boss's Orders\n" }, response.parsed_body)

    # A visitor's refusal is the sign-in page, the answer DecksController gives an unknown key too.
    sign_out users(:two)
    get export_deck_path(@deck, style: "cardmarket_missing")
    assert_redirected_to new_user_session_path
  end

  test "the export menu splits the Cardmarket wishlist for the owner of a physical deck only" do
    missing = export_deck_path(@deck, style: "cardmarket_missing")
    whole = export_deck_path(@deck, style: "cardmarket")

    @deck.update!(physical: true, shared: true)
    get deck_path(@deck)

    assert_select ".dropdown-item[data-clipboard-url-value=?]", missing, text: "Copy as Cardmarket wishlist (missing copies)"
    assert_select ".dropdown-item[data-clipboard-url-value=?]", whole, text: "Copy as Cardmarket wishlist (whole deck)"

    sign_out @user
    get deck_path(@deck)

    assert_select ".dropdown-item[data-clipboard-url-value=?]", whole, text: "Copy as Cardmarket wishlist"
    assert_select "[data-clipboard-url-value=?]", missing, count: 0

    sign_in @user
    @deck.update!(physical: false)
    get deck_path(@deck)

    assert_select ".dropdown-item[data-clipboard-url-value=?]", whole, text: "Copy as Cardmarket wishlist"
    assert_select "[data-clipboard-url-value=?]", missing, count: 0
  end

  # --- proxy sheet -------------------------------------------------------------------------------
  # The fixtures carry no image_url, so every slot is a placeholder and nothing reaches the network.

  test "the proxy sheet downloads as a PDF named after the deck" do
    @deck.deck_cards.destroy_all
    @deck.deck_cards.create!(card: cards(:honedge), quantity: 4)

    get proxy_sheet_deck_path(@deck)

    assert_response :success
    assert_equal "application/pdf", response.media_type
    assert response.body.start_with?("%PDF")
    assert_match(/attachment; filename="original-proxies\.pdf"/, response.headers["Content-Disposition"])
  end

  test "the missing proxy sheet tells the owner when every copy is already backed" do
    @deck.update!(physical: true)
    @deck.deck_cards.destroy_all
    @deck.deck_cards.create!(card: cards(:honedge), quantity: 2, owned_copies: 2)

    get proxy_sheet_deck_path(@deck, missing: "1")

    assert_redirected_to deck_path(@deck)
    assert_equal Decks::ProxySheetExporter::NOTHING_MISSING, flash[:notice]
  end

  test "an empty deck has no proxy sheet" do
    @deck.deck_cards.destroy_all

    get proxy_sheet_deck_path(@deck)

    assert_redirected_to deck_path(@deck)
    assert_equal Decks::ProxySheetExporter::EMPTY_DECK, flash[:notice]
  end

  test "a deck with too many printings is refused rather than fetched" do
    @deck.deck_cards.destroy_all
    @deck.deck_cards.create!(card: cards(:honedge), quantity: 1)
    @deck.deck_cards.create!(card: cards(:doublade), quantity: 1)

    with_constant(Decks::ProxySheetExporter, :MAX_PRINTINGS, 1) do
      get proxy_sheet_deck_path(@deck)
    end

    assert_redirected_to deck_path(@deck)
    assert_match(/1 different printings/, flash[:alert])
  end

  test "a sheet past the copies cap is refused with the reason" do
    @deck.deck_cards.destroy_all
    @deck.deck_cards.create!(card: cards(:honedge), quantity: Decks::ProxySheetExporter::MAX_COPIES + 1)

    get proxy_sheet_deck_path(@deck)

    assert_redirected_to deck_path(@deck)
    assert_match(/at most #{Decks::ProxySheetExporter::MAX_COPIES} cards/, flash[:alert])
  end

  test "a stranger gets a shared deck's whole proxy sheet and never the missing one" do
    @deck.update!(shared: true, physical: true)
    @deck.deck_cards.destroy_all
    @deck.deck_cards.create!(card: cards(:honedge), quantity: 4, owned_copies: 3)
    sign_in users(:two)

    get proxy_sheet_deck_path(@deck, missing: "1")
    assert_response :not_found

    get proxy_sheet_deck_path(@deck)
    assert_response :success
    assert_equal "application/pdf", response.media_type

    # Only "1" asks for the missing style; anything else is the whole sheet, not a refusal.
    get proxy_sheet_deck_path(@deck, missing: "0")
    assert_response :success
  end

  # The lookup is unscoped, so `authorize` has to come before anything that costs: a refused reader
  # must not make the app fetch a single image on their behalf.
  test "a stranger gets no proxy sheet of a private deck, and nothing is fetched for them" do
    fetched = with_card_art(cards(:honedge))
    @deck.deck_cards.destroy_all
    @deck.deck_cards.create!(card: cards(:honedge), quantity: 1)
    sign_in users(:two)

    get proxy_sheet_deck_path(@deck)
    assert_response :not_found

    sign_out users(:two)
    get proxy_sheet_deck_path(@deck)
    assert_redirected_to new_user_session_path

    assert_empty fetched
  ensure
    restore_http_fetcher
  end

  test "the proxy sheet draws the fetched art through the whole request" do
    fetched = with_card_art(cards(:honedge))
    @deck.deck_cards.destroy_all
    @deck.deck_cards.create!(card: cards(:honedge), quantity: 2)

    get proxy_sheet_deck_path(@deck)

    assert_response :success
    assert_equal [ cards(:honedge).image_url ], fetched
    assert_equal 2, response.body.scan(%r{cm\s*/I\d+ Do}).size, response.body.scan(%r{/I\d+ Do}).inspect
  ensure
    restore_http_fetcher
  end

  test "the export menu offers the proxy sheet in two styles to the owner of a physical deck only" do
    whole = proxy_sheet_deck_path(@deck)
    missing = proxy_sheet_deck_path(@deck, missing: "1")

    @deck.update!(physical: true, shared: true)
    get deck_path(@deck)

    # A plain download: Turbo would fetch the PDF and try to render it as a page.
    assert_select "a.dropdown-item[href=?][data-turbo=false]", missing, text: "Download proxy sheet (missing copies)"
    assert_select "a.dropdown-item[href=?][data-turbo=false]", whole, text: "Download proxy sheet (whole deck)"

    sign_out @user
    get deck_path(@deck)

    assert_select "a.dropdown-item[href=?][data-turbo=false]", whole, text: "Download proxy sheet"
    assert_select "a[href=?]", missing, count: 0
    # The size is only right at 100%, which is the one thing the PDF cannot enforce.
    assert_select "a.dropdown-item[href=?][title*=?]", whole, "actual size"

    sign_in @user
    @deck.update!(physical: false)
    get deck_path(@deck)

    assert_select "a.dropdown-item[href=?][data-turbo=false]", whole, text: "Download proxy sheet"
    assert_select "a[href=?]", missing, count: 0
  end

  test "the export menu offers the owner the tournament PDF and a visitor everything else" do
    @deck.update!(shared: true)

    get deck_path(@deck)

    assert_response :success
    assert_select ".dropdown-item", text: "Copy for TCG Live"
    assert_select ".dropdown-item", text: "Copy as Cardmarket wishlist"
    assert_select ".dropdown-item", text: "Copy as image"
    assert_select ".dropdown-item", text: "Download as image"
    assert_select ".dropdown-item", text: "Download as tournament PDF"
    # The clipboard items carry the URL they copy; a missing value is a button that silently
    # copies nothing.
    assert_select ".dropdown-item[data-clipboard-url-value=?]", export_deck_path(@deck)
    assert_select ".dropdown-item[data-clipboard-url-value=?]", export_deck_path(@deck, style: "cardmarket")

    sign_out @user
    get deck_path(@deck)

    assert_response :success
    assert_select ".dropdown-item", text: "Copy for TCG Live"
    assert_select ".dropdown-item", text: "Download as image"
    # The one item the public page must not carry: tournament_pdf? is owner-only because it
    # reads one of the owner's profiles, so offering it here would be a button that 404s.
    assert_select ".dropdown-item", text: "Download as tournament PDF", count: 0
  end

  test "the shared index lays out its rows and pager with classes the stylesheet defines" do
    sign_out @user
    # One more than SHARED_PER_PAGE, so the pager renders at all.
    (DecksController::SHARED_PER_PAGE + 1).times do |i|
      Deck.create!(user: users(:two), name: "Shared #{i}", shared: true, standard_pool: standard_pools(:twm_por))
    end

    get shared_decks_path

    assert_response :success
    # application.css is the app's only stylesheet, and it has no rule for `.deck-list`,
    # `.pagination` or `.pagination-position`. A class it does not define is a page with no
    # layout, which no assertion about content can see.
    assert_select "div.decks-grid .deck-item"
    assert_select "div.deck-list", count: 0
    assert_select ".cards-pagination .cards-pagination-info"
    assert_select "nav.pagination", count: 0
    # Rows, pager and empty state inside the frame; the filter bar outside it.
    assert_select "turbo-frame[id=?] .decks-grid", Decks::SharedIndexView::FRAME_ID
    assert_select "turbo-frame[id=?] .cards-pagination", Decks::SharedIndexView::FRAME_ID
    assert_select "turbo-frame[id=?] form.deck-filters", Decks::SharedIndexView::FRAME_ID, count: 0
    # A pager link inside a frame navigates the frame and leaves the address bar behind
    # without this; a deck row escapes the frame through DeckCard's own _top.
    assert_select ".cards-pagination-link[data-turbo-action=?]", "replace"
    assert_select ".deck-item-link[data-turbo-frame=?]", "_top"
  end

  test "the shared index's empty state uses a class the stylesheet defines" do
    sign_out @user
    Deck.update_all(shared: false)

    get shared_decks_path

    assert_response :success
    assert_select "p.empty-state", text: "No shared decks yet."
    assert_includes File.read(Rails.root.join("app/assets/stylesheets/application.css")), ".empty-state"
  end

  test "the shared index survives a page parameter that is not a number" do
    sign_out @user

    # PubliclyReachable rescues RecordNotFound and NotAuthorizedError, nothing else, so a
    # NoMethodError here is an unhandled 500 on an endpoint any crawler can reach.
    get shared_decks_path(page: { a: "b" })
    assert_response :success

    get shared_decks_path, params: { page: [ "1" ] }
    assert_response :success
  end

  test "sharing works on a Standard deck that predates the pool anchor" do
    # A pre-backfill row, or any environment that skipped standard_pools:backfill_anchors:
    # the column is there, `validates :standard_pool, presence:, if: :standard?` is there,
    # and nothing has filled it in. An `update!` would rejoin that validation and leave the
    # deck neither shareable nor unshareable.
    @deck.update_column(:standard_pool_id, nil)

    patch share_deck_path(@deck), params: { shared: "1" }, as: :turbo_stream

    assert_response :success
    assert_predicate @deck.reload, :shared?
  end

  test "a client that does not speak turbo_stream is sent to the deck, not to a missing template" do
    # share has only a .turbo_stream.erb behind it. Without a format branch an
    # `Accept: text/html` request raises MissingTemplate *after* the flag has committed:
    # the write lands and the response is a 500.
    patch share_deck_path(@deck), params: { shared: "1" }

    assert_redirected_to deck_path(@deck)
    assert_predicate @deck.reload, :shared?
  end

  test "a visitor who opens a shared deck is returned to it after signing in" do
    sign_out @user
    @deck.update!(shared: true)

    get deck_path(@deck)

    assert_response :success
    assert_equal deck_path(@deck), session["user_return_to"]
  end

  test "a prefetch of a shared deck does not hijack where sign-in returns to" do
    sign_out @user
    @deck.update!(shared: true)

    # Turbo 8 prefetches on hover by default and marks the request with this header. Without
    # the guard, hovering a link rewrites user_return_to for a page nobody opened.
    get deck_path(@deck), headers: { "X-Sec-Purpose" => "prefetch" }

    assert_response :success
    assert_nil session["user_return_to"]
  end

  test "a member reading someone else's shared deck keeps their own return-to" do
    theirs = decks(:two)
    theirs.update!(user: users(:two), shared: true)

    get deck_path(theirs)

    assert_response :success
    assert_nil session["user_return_to"]
  end

  # `@deck.user_id == current_user&.id` was true with both sides nil, so an ownerless field list
  # served the owner's page — inline editing, allocation steppers and all — to the public.
  test "a visitor on an ownerless shared deck gets the public page, not the owner's" do
    sign_out @user

    get deck_path(decks(:field_list))

    assert_response :success
    assert_select ".deck-card-item"
    assert_select "form.deck-form", count: 0
    assert_select ".deck-actions-dropdown", count: 0
  end

  # `cards.subtype` is a free scraped string and Cards::Fetcher writes whatever follows
  # "Trainer - ": every tool in the catalogue carries "Tool", while
  # Decks::ShowView::TRAINER_SUBTYPE_LABELS only knew "Pokémon Tool" — so all 76 of them fell
  # through to the "Other" heading. No fixture card carried a trainer subtype at all, which is
  # why this rendering had never been asserted on.
  test "a deck's trainers are filed under their own subtype headings, both spellings of Tool included" do
    [ "Supporter", "Item", "Tool", "Pokémon Tool", "Stadium" ].each_with_index do |subtype, index|
      card = Card.create!(name: "Trainer #{index}", card_type: "Trainer", subtype: subtype,
                          set_name: "TST", set_number: "#{index + 1}", rarity: "Common")
      @deck.deck_cards.create!(card: card, quantity: 1)
    end

    get deck_path(@deck)
    assert_response :success

    headings = css_select(".deck-subsection h3").map { |node| node.text.split(" (").first }
    assert_equal [ "Supporter", "Item", "Tool", "Stadium" ], headings,
      "trainers must be filed in the decklist's own order, with the two Tool spellings collapsed"
    # The two spellings share one heading rather than producing two identically titled sections.
    assert_equal "Tool (2 — 2 unique)", css_select(".deck-subsection h3")[2].text
  end

  # Decks::PublicShowView is a separate file, not a flag, so it has to be fixed and asserted on
  # separately — it groups the same cards through the same table and had the same two bugs.
  test "a public deck's trainers are filed the same way, without a duplicate Tool heading" do
    stranger = users(:two)
    @deck.update!(shared: true)

    [ "Supporter", "Tool", "Pokémon Tool" ].each_with_index do |subtype, index|
      card = Card.create!(name: "Public trainer #{index}", card_type: "Trainer", subtype: subtype,
                          set_name: "PUB", set_number: "#{index + 1}", rarity: "Common")
      @deck.deck_cards.create!(card: card, quantity: 1)
    end

    sign_in stranger
    get deck_path(@deck)
    assert_response :success

    headings = css_select(".deck-subsection h3").map { |node| node.text.split(" (").first }
    assert_equal [ "Supporter", "Tool" ], headings,
      "the public view must collapse the two Tool spellings into one heading, and file neither under Other"
  end

  # Parsed with Nokogiri::HTML5 rather than `assert_select`, and that is the whole point of the
  # test: `assert_select` uses the HTML4 parser, which nests `<a>` inside `<a>` happily, while a
  # browser runs the adoption-agency algorithm and closes the outer anchor at the second start
  # tag. An archetype badge rendered inside `a.deck-item-link` therefore ended the deck's own link
  # after the `<h2>`, dropping the description and the card count out of it — a real, clickable
  # regression that every assert_select in the suite reported as fine.
  test "a deck card's whole body stays inside the deck's own link" do
    @deck.update!(archetype: archetypes(:ogerpon))

    get decks_path
    assert_response :success

    card = Nokogiri::HTML5(response.body).css(".deck-item").find do |node|
      node.at_css("h2")&.text == @deck.name
    end
    assert card, "expected a deck card for #{@deck.name}"

    link = card.at_css("a.deck-item-link")
    assert link.at_css("p.deck-card-count"),
      "the card count must sit inside the deck's link — a nested anchor closes it early"
    assert_empty link.css("a"),
      "no anchor may be nested inside the deck card's link"
  end

  # The same rule on the two surfaces that render Decks::PublicBadges instead of
  # ClassificationBadges, and the reason it is a second test rather than a third `get` in the one
  # above: those two answer for a *visitor*, so they were outside every assertion this file made
  # while the badge carried no link at all. The day /archetypes went public and the badge grew an
  # `href`, both of them nested an anchor inside the deck's own — measured before the fix, the
  # description and the card count both fell outside `a.deck-item-link` entirely.
  test "a shared deck card's whole body stays inside its link, badge and all" do
    sign_out @user
    theirs = decks(:two)
    theirs.update!(user: users(:two), shared: true, archetype: archetypes(:ogerpon),
                   description: "A shared list")

    get shared_decks_path
    assert_response :success

    card = Nokogiri::HTML5(response.body).css(".deck-item").find do |node|
      node.at_css("h2")&.text == theirs.name
    end
    assert card, "expected a deck card for #{theirs.name}"

    link = card.at_css("a.deck-item-link")
    assert link.at_css("p.deck-card-count"),
      "the card count must sit inside the deck's link — a nested anchor closes it early"
    assert link.at_css("p.deck-description"),
      "the description must sit inside the deck's link too"
    assert_empty link.css("a"),
      "the archetype badge must not be a link inside the deck card's link"
    # …and the badge is there at all: an empty link passes the line above trivially, and the
    # shared grid keeps Decks::DeckCard's `archetype_badge: true` default, which only the
    # archetype's own page turns off.
    # Read as text, not as `at_css(…, text:)`: Nokogiri takes a trailing Hash as a namespace map
    # and ignores `text:` without a word, which made the first version of this line pass with the
    # badge gone.
    assert_includes link.at_css(".deck-badges").text, archetypes(:ogerpon).name,
      "the shared grid names the deck's archetype"
  end

  test "the dashboard showcase's deck tiles carry no nested anchor either" do
    sign_out @user
    decks(:two).update!(user: users(:two), shared: true, archetype: archetypes(:ogerpon))

    get dashboard_path
    assert_response :success

    # The tile for *this* deck, not the first one on the page: the showcase lists several shared
    # decks and only a tagged one renders an archetype badge, so `at_css` picked a tile that
    # could not exhibit the bug and both assertions below passed over it.
    tile = Nokogiri::HTML5(response.body).css("a.dashboard-showcase-deck").find do |node|
      node.text.include?(decks(:two).name)
    end
    assert tile, "expected a showcase tile for #{decks(:two).name}"
    # The containment assertion comes first, and `assert_empty tile.css("a")` alone is why: when
    # the parser closes the tile at a nested anchor, that anchor becomes the tile's *sibling*, so
    # the emptiness check passes over broken markup. What actually distinguishes the two outcomes
    # is whether the badges are still inside.
    assert tile.at_css(".deck-badges"),
      "the badges must sit inside the tile's link — a nested anchor closes it early"
    assert_empty tile.css("a"),
      "the archetype badge must not be a link inside the showcase tile's link"
  end

  # /decks/:id/odds is public on a shared deck and owner-only on a private one, through
  # DeckPolicy#show? — the same rule that decides who may read the decklist, because this page is a
  # pure function of that decklist and a rule of its own could only ever disagree with itself.
  test "the owner reads the odds of their own private deck" do
    deck = @user.decks.create!(name: "Private", standard_pool: standard_pools(:twm_por))
    deck.deck_cards.create!(card: cards(:honedge), quantity: 4)

    get odds_deck_path(deck)

    assert_response :success
    assert_select "h1", /Build odds/
  end

  test "a visitor reads the odds of a shared deck" do
    deck = @user.decks.create!(name: "Public", shared: true, standard_pool: standard_pools(:twm_por))
    deck.deck_cards.create!(card: cards(:honedge), quantity: 4)
    sign_out @user

    get odds_deck_path(deck)

    assert_response :success
  end

  # An unknown key and a deck that is not yours have to stay one answer, or the endpoint is an
  # existence oracle for private decks.
  test "a visitor asking for a private deck's odds is answered like an unknown key" do
    deck = @user.decks.create!(name: "Private", standard_pool: standard_pools(:twm_por))
    sign_out @user

    get odds_deck_path(deck)
    private_deck = response.status

    get "/decks/thiskeydoesnotexist22/odds"

    assert_equal response.status, private_deck
  end

  test "a signed-in member asking for somebody else's private deck's odds gets a 404" do
    other = users(:two).decks.create!(name: "Theirs", standard_pool: standard_pools(:twm_por))

    get odds_deck_path(other)

    assert_response :not_found
  end

  # The page precomputes a curve per group in Ruby, so its cost must not grow with the decklist.
  # force_over_allocation is not needed here — this action runs no allocation service — but the two
  # measurements still have to straddle no branch: the role-label query is issued unconditionally by
  # Decks::Odds::Groups for exactly that reason.
  test "the odds page costs a fixed number of queries however large the deck" do
    deck = @user.decks.create!(name: "Odds", standard_pool: standard_pools(:twm_por))
    deck.deck_cards.create!(card: cards(:honedge), quantity: 4)

    get odds_deck_path(deck) # warm the session: the first request of a test also loads the Devise user

    small = count_queries { get odds_deck_path(deck) }

    FLAT_COST_EXTRA_CARDS.each { |name| deck.deck_cards.create!(card: cards(name), quantity: 4) }
    deck.deck_cards.create!(card: cards(:budew_asc), quantity: 4)
    deck.deck_cards.create!(card: cards(:teal_mask_ogerpon_ex), quantity: 4)

    large = count_queries { get odds_deck_path(deck) }

    assert_response :success
    assert_equal small, large, "query count grew with the decklist: #{small} -> #{large}"
  end

  # The combination's answer rides on the page's own reads and adds none of its own — which is what
  # lets #odds skip the early return every other framed action makes, and what keeps a click of the
  # picker as cheap as the page it sits on.
  #
  # Asserted as an equality and not as `frame <= page`: the action runs the same code either way, so
  # the inequality holds under every implementation, right or wrong, and would pass a version that
  # had quietly stopped answering the frame at all. The second half is the property the first one
  # rests on, measured directly against a Report that is already built — uncached, because
  # SQLCounter ignores CACHE events and a query served from the query cache would read as zero.
  test "the combination frame costs no more than the page" do
    deck = @user.decks.create!(name: "Odds", standard_pool: standard_pools(:twm_por))
    deck.deck_cards.create!(card: cards(:honedge), quantity: 4)
    deck.deck_cards.create!(card: cards(:bosss_orders_meg), quantity: 4)
    param = "#{Decks::Odds::Groups.key_for(cards(:honedge))}|" \
            "#{Decks::Odds::Groups.key_for(cards(:bosss_orders_meg))}"

    get odds_deck_path(deck) # warm the session: the first request of a test also loads the Devise user

    page = count_queries { get odds_deck_path(deck) }
    frame = count_queries do
      get odds_deck_path(deck, combo: param),
        headers: { "Turbo-Frame" => Decks::Odds::ComboFrame::FRAME_ID }
    end

    assert_response :success
    assert_equal page, frame, "the combination frame costs #{frame} queries against the page's #{page}"

    report = Decks::Odds::Report.call(deck.reload)

    assert_equal 0, ActiveRecord::Base.uncached {
      count_queries { Decks::Odds::Combo.call(report: report, param: param) }
    }
  end

  # Both deck pages link to the odds, because the page is a function of the decklist alone and both
  # readers can see the decklist. "Match stats" rather than "Stats", so the two are told apart: one
  # is how the deck has done, the other how it opens.
  test "the owner's deck page links to the odds and to the match stats" do
    get deck_path(@deck)

    assert_select "a[href=?]", odds_deck_path(@deck), text: "Odds"
    assert_select "a[href=?]", stats_deck_path(@deck), text: "Match stats"
  end

  test "a visitor's shared deck page links to the odds and not to the match stats" do
    @deck.update!(shared: true)
    sign_out @user

    get deck_path(@deck)

    assert_select "a[href=?]", odds_deck_path(@deck), text: "Odds"
    assert_select "a[href=?]", stats_deck_path(@deck), count: 0
    assert_select "a[href=?]", deck_versions_path(@deck), count: 0
  end

  # An ownerless field list is shared by construction, and is the population the page is most
  # interesting on: it is somebody else's tournament list, and nothing about it is private.
  test "an ownerless field list offers its odds to a visitor" do
    sign_out @user
    field_list = decks(:field_list)

    get deck_path(field_list)

    assert_select "a[href=?]", odds_deck_path(field_list), text: "Odds"
  end

  # --- stats, scoped by version -------------------------------------------------------------

  test "stats covers every version by default" do
    two_versions_played

    get stats_deck_path(@deck)

    assert_response :success
    assert_select ".data-table-cell", text: "Teal Mask Ogerpon ex"
    assert_select ".data-table-cell", text: "Standings Marker"
  end

  test "stats scoped to version 1 shows version 1's matches alone" do
    two_versions_played

    get stats_deck_path(@deck, version: 1)

    assert_select ".data-table-cell", text: "Teal Mask Ogerpon ex"
    assert_select ".data-table-cell", text: "Standings Marker", count: 0
  end

  test "stats scoped to version 2 shows version 2's matches alone" do
    two_versions_played

    get stats_deck_path(@deck, version: 2)

    assert_select ".data-table-cell", text: "Teal Mask Ogerpon ex", count: 0
    assert_select ".data-table-cell", text: "Standings Marker"
  end

  test "stats for a version that does not exist falls back to all of them" do
    two_versions_played

    get stats_deck_path(@deck, version: 99)

    assert_response :success
    assert_select ".data-table-cell", text: "Teal Mask Ogerpon ex"
    assert_select ".data-table-cell", text: "Standings Marker"
  end

  # The record is counted over every result whatever the scope, so the table can pick the scope.
  test "stats opens with one row per version and its record" do
    two_versions_played

    get stats_deck_path(@deck)

    rows = css_select(".version-summary .data-table-body .data-table-row")
    # Version, W and L — the first, fourth and fifth of Decks::VersionSummaryTable::COLUMNS.
    records = rows.map { |row| row.css(".data-table-cell").map { |cell| cell.text.strip }.values_at(0, 3, 4) }
    assert_equal [ %w[v1 1 0], %w[v2 0 1] ], records
  end

  test "stats hands the view every version's period" do
    two_versions_played

    get stats_deck_path(@deck, version: 2)

    periods = controller.instance_variable_get(:@periods)
    assert_equal @deck.deck_versions.ids.sort, periods.keys.sort
    assert_equal [ 1, 1 ], @deck.deck_versions.map { |v| periods[v.id].results }
  end

  test "stats costs the same with one version as with three" do
    two_versions_played
    get stats_deck_path(@deck) # warm the session

    small = ActiveRecord::Base.uncached { count_queries { get stats_deck_path(@deck) } }
    @deck.deck_cards.create!(card: cards(:froakie_twm), quantity: 1)
    v3 = Decks::VersionSnapshot.call(@deck)
    @deck.deck_results.create!(result: "draw", deck_version: v3, archetype: archetypes(:budew_ogerpon))
    large = ActiveRecord::Base.uncached { count_queries { get stats_deck_path(@deck) } }

    assert_response :success
    assert_equal small, large, "query count grew with the version count: #{small} -> #{large}"
  end

  # --- rounds and byes (#275) ------------------------------------------------------------------

  # Highest + 1, not the lowest free number: rounds 1 and 3 offer 4, where the other rule would
  # offer 2. A participation with no result is absent from next_rounds and offered round 1.
  test "the result modal offers each participation its next round" do
    empty = participation_of_its_own(@deck, 0)
    played = participation_of_its_own(@deck, 1)
    [ 1, 3 ].each { |round| @deck.deck_results.create!(result: "win", tournament_entry: played, round: round) }

    get deck_path(@deck)

    assert_response :success
    select = "dialog.result-modal select[name='deck_result[tournament_entry_id]']"
    assert_select "#{select} option[value=?][data-next-round='1']", empty.id.to_s
    assert_select "#{select} option[value=?][data-next-round='4']", played.id.to_s
  end

  # The prefill is computed from deck_results, which owner_show already preloads: a literal,
  # measured before the round existed in any view, so a prefill that queried per participation —
  # or reloaded the results — moves it.
  test "the deck page's cost with participations holding rounds is pinned" do
    get deck_path(@deck) # warm the session

    3.times do |i|
      entry = participation_of_its_own(@deck, i)
      [ 1, 2 ].each { |round| @deck.deck_results.create!(result: "win", tournament_entry: entry, round: round) }
    end

    assert_equal 17, count_queries { get deck_path(@deck) }
    assert_response :success
  end

  # A bye is not a game played: the total is the sum of the four counts, and the win rate is wins
  # over that total, on the overall figures and on the version's row alike.
  test "a bye counts in no figure of the stats page" do
    bye_beside_a_win

    get stats_deck_path(@deck)

    assert_response :success
    assert_equal "1", stat_value("total")
    assert_equal "100%", stat_value("win rate")
    version_row = css_select(".version-summary .data-table-body .data-table-row").first
    # Win% is the eighth of Decks::VersionSummaryTable::COLUMNS.
    assert_equal "100%", version_row.css(".data-table-cell")[7].text.strip
    assert_no_match(/Unknown/, response.body)
  end

  test "a bye opens no Unknown row on the matchups page and is not in its total" do
    bye_beside_a_win
    @deck.update!(archetype: archetypes(:ogerpon))

    get matchups_decks_path

    assert_response :success
    section = css_select(".matchup-archetype-section").find { |s| s.at_css("h2").text == archetypes(:ogerpon).name }
    total = section.css(".stat").find { |stat| stat.at_css(".stat-label").text == "total" }
    games = DeckResult.games.where(deck: @user.decks.where(archetype: archetypes(:ogerpon))).count
    assert_equal games.to_s, total.at_css(".stat-value").text
    assert_no_match(/Unknown/, section.to_html)
  end

  # A bye has no opponent, so a selection of byes alone has no matchup to tabulate: no heading over
  # an empty table, and the matchups page does not say "no results" about a logged bye.
  test "a deck whose only results are byes shows no archetype table and no false 'no results'" do
    @deck.deck_results.destroy_all
    @deck.deck_results.create!(result: "bye", tournament_entry: tournament_entries(:one), round: 1)
    @deck.update!(archetype: archetypes(:ogerpon))

    get stats_deck_path(@deck)
    assert_response :success
    assert_select "h2", text: "By Archetype", count: 0

    get matchups_decks_path
    section = css_select(".matchup-archetype-section").find { |s| s.at_css("h2").text == archetypes(:ogerpon).name }
    assert_equal "No games logged yet.", section.at_css(".matchup-no-results").text
  end

  private

  # One win and one bye, both in round order at the fixture participation, and nothing else.
  def bye_beside_a_win
    @deck.deck_results.destroy_all
    entry = tournament_entries(:one)
    @deck.deck_results.create!(result: "win", tournament_entry: entry, round: 1, archetype: archetypes(:ogerpon))
    @deck.deck_results.create!(result: "bye", tournament_entry: entry, round: 2)
  end

  def stat_value(label)
    stat = css_select(".deck-show-stats .stat").find { |s| s.at_css(".stat-label").text == label }
    stat.at_css(".stat-value").text
  end

  # Gives the card an art URL and stubs HttpFetcher to answer it with a small PNG, recording each
  # URL asked for. Pair with restore_http_fetcher in an `ensure`.
  def with_card_art(card)
    require "vips"
    card.update_column(:image_url, "https://cdn.test/#{card.set_name}_#{card.set_number}.png")
    bytes = (Vips::Image.black(46, 64) + [ 120, 60, 30 ]).cast(:uchar).pngsave_buffer
    fetched = []
    @original_http_fetcher_call = HttpFetcher.method(:call)
    HttpFetcher.define_singleton_method(:call) { |url, **| fetched << url; bytes }
    fetched
  end

  def restore_http_fetcher
    HttpFetcher.define_singleton_method(:call, @original_http_fetcher_call) if @original_http_fetcher_call
  end

  # v1 won against Ogerpon; the list then changed, and v2 lost against the marker archetype.
  def two_versions_played
    @deck.deck_results.destroy_all
    @deck.deck_results.create!(result: "win", deck_version: deck_versions(:one), archetype: archetypes(:ogerpon))
    @deck.deck_cards.create!(card: cards(:doublade), quantity: 1)
    v2 = Decks::VersionSnapshot.call(@deck)
    @deck.deck_results.create!(result: "loss", deck_version: v2, archetype: archetypes(:standings_marker))
  end

  # A pool nothing else shares, so that a page rendering N decks has N pool names to
  # resolve. Dated well before twm_por, so StandardPool.current is untouched.
  # One participation, in an event and under a profile nothing else shares — see the flat-cost
  # test above for why sharing either would hide the N+1 it guards.
  def participation_of_its_own(deck, index)
    event = Tournament.create!(
      name: "Quiet Open #{index}", date: Date.new(2026, 5, 1) + index,
      tier: "league_cup", format: "expanded", created_by: @user
    )
    profile = @user.tournament_profiles.create!(
      player_name: "Player #{index}", player_id: "200000#{index}", date_of_birth: Date.new(2000, 1, 1)
    )
    @user.tournament_entries.create!(tournament: event, deck: deck, deck_version: deck_version_for(deck),
      tournament_profile: profile)
  end

  def pool_of_its_own(index)
    set = CardSet.create!(code: "Q#{index}", name: "Quiet Set #{index}", release_date: Date.new(2025, 1, 1))
    StandardPool.create!(
      first_card_set: card_sets(:twm), last_card_set: set, regulation_marks: %w[G H],
      released_on: Date.new(2025, 1, 1) + index, legal_on: Date.new(2025, 2, 1) + index
    )
  end

  # Three decks whose name, id and created_at orders all disagree with their updated_at order, so
  # the default sort cannot pass by accident on any of the other three columns, in either
  # direction: expected [newest, middle, @deck]; created_at ASC is [middle, newest, @deck] and DESC
  # [@deck, newest, middle]; id ASC is [@deck, newest, middle] (fixture ids sit below new rows'). "alpha" is
  # lowercase so that a case-sensitive name sort (BINARY puts it after "Zebra") is caught too.
  def decks_in_three_orders
    @deck.update!(name: "Middle")
    @deck.update_columns(created_at: 1.day.ago, updated_at: 5.days.ago)
    newest = @user.decks.create!(name: "Zebra", standard_pool: standard_pools(:twm_por))
    newest.update_columns(created_at: 3.days.ago, updated_at: 1.hour.ago)
    middle = @user.decks.create!(name: "alpha", standard_pool: standard_pools(:twm_por))
    middle.update_columns(created_at: 9.days.ago, updated_at: 2.days.ago)
    [ newest, middle, @deck ]
  end

  def rendered_deck_ids
    response.body.scan(/id="deck-(\d+)"/).flatten.map(&:to_i)
  end

  test "index lists decks most recently updated first by default" do
    expected = decks_in_three_orders

    get decks_path

    assert_response :success
    assert_equal expected.map(&:id), rendered_deck_ids
    assert_select "form.deck-filters[data-turbo-frame=deck_results] select[name=sort] option[selected][value='']",
                  text: "Recently updated"
    assert_select "form.deck-filters a[data-card-filter-target=clear][hidden]"
  end

  test "index sorts decks by name, ignoring case, when asked" do
    newest, middle, original = decks_in_three_orders

    get decks_path(sort: "name")

    assert_response :success
    assert_equal [ middle, original, newest ].map(&:id), rendered_deck_ids
    assert_select "form.deck-filters[data-turbo-frame=deck_results] select[name=sort] option[selected][value=name]"
    # Off the default order counts as a state Clear resets, the same test card-filter runs in JS.
    assert_select "form.deck-filters a[data-card-filter-target=clear]:not([hidden])"
  end

  test "index falls back to the default order on an unknown sort" do
    expected = decks_in_three_orders

    [ "created_at", "name; DROP TABLE decks", "" ].each do |sort|
      get decks_path(sort: sort)

      assert_response :success
      assert_equal expected.map(&:id), rendered_deck_ids, "sort=#{sort.inspect}"
    end
    get decks_path(sort: [ "name" ])
    assert_equal expected.map(&:id), rendered_deck_ids, "an array param must not sort"
  end

  # The filter bar submits into the results frame, so the sort has to hold there as well as on a
  # full page, and alongside a filter rather than instead of one.
  test "the name sort holds on a frame request alongside a filter" do
    newest, middle, original = decks_in_three_orders
    @user.decks.create!(name: "Expanded one", format: "expanded")

    get decks_path(sort: "name", format: "standard"), headers: { "Turbo-Frame" => "deck_results" }

    assert_response :success
    assert_equal [ middle, original, newest ].map(&:id), rendered_deck_ids
  end

  # Out of scope for the new order: the public listing still puts the newest *shared* deck first,
  # and updated_at — now the tempting column — must not leak into it.
  test "the shared listing keeps its created_at order" do
    older = users(:two).decks.create!(name: "Older share", shared: true, standard_pool: standard_pools(:twm_por))
    older.update_columns(created_at: 1.day.ago, updated_at: 1.hour.ago)
    newer = users(:two).decks.create!(name: "Newer share", shared: true, standard_pool: standard_pools(:twm_por))
    newer.update_columns(created_at: 1.hour.ago, updated_at: 3.days.ago)

    get shared_decks_path

    ids = rendered_deck_ids
    assert_operator ids.index(newer.id), :<, ids.index(older.id)
  end

  # Sharing changes who can see a deck, not what it is, so it must not float the deck to the top.
  test "sharing a deck does not move its updated_at" do
    @deck.update_columns(updated_at: 3.days.ago)
    stamp = @deck.reload.updated_at

    patch share_deck_path(@deck), params: { shared: "1" }, as: :turbo_stream

    assert @deck.reload.shared
    assert_equal stamp.to_i, @deck.updated_at.to_i
  end

  # The spotlight's "See all N decks" lands on /decks with only `q`: the rows it showed have to be
  # the first rows there.
  test "the spotlight's decks are the first rows of the page its See all link opens" do
    expected = decks_in_three_orders.first(2).map(&:id)
    # update_columns keeps the three updated_at values; name_normalized is what Deck.search reads.
    @user.decks.each do |deck|
      name = "Ogerpon #{deck.name}"
      deck.update_columns(name: name, name_normalized: name.downcase)
    end

    spotlight = Search::Global.call(user: @user, query: "ogerpon", limit: 2).decks.map(&:id)
    get decks_path(q: "ogerpon")

    # Pinned, not only paired: both sides agreeing on the wrong order would satisfy the pairing.
    assert_equal expected, spotlight
    assert_equal spotlight, rendered_deck_ids.first(2)
  end
end

# The picker was soldered to a deck: it read @deck.key for the Suggest button and
# @deck.archetype&.name for the input's value. A standings row has an archetype and no deck, and
# a degraded copy of this picker was the alternative to extracting it.
class DecksControllerArchetypePickerTest < ActionDispatch::IntegrationTest
  test "the archetype picker renders without a deck, minus the Suggest button" do
    # Rendered through a form for a record that is not a Deck, which is the whole point.
    html = ApplicationController.render(
      inline: <<~ERB,
        <%= form_with(model: TournamentStanding.new, url: "/nowhere") do |f| %>
          <%= render Ui::ArchetypePicker.new(form: f) %>
        <% end %>
      ERB
      layout: false
    )

    assert_includes html, "data-controller=\"archetype-picker\""
    assert_includes html, "archetype-picker-target=\"input\""
    refute_includes html, ">Suggest<"
    # Never a stale deck key: the Suggest handler is the only reader, and it must see nothing.
    refute_includes html, "archetype-picker-deck-key-value"
  end

  test "the archetype picker keeps its Suggest button when given a deck key" do
    html = ApplicationController.render(
      inline: <<~ERB,
        <%= form_with(model: Deck.new, url: "/nowhere") do |f| %>
          <%= render Ui::ArchetypePicker.new(form: f, deck_key: "abc123") %>
        <% end %>
      ERB
      layout: false
    )

    assert_includes html, ">Suggest<"
    assert_includes html, "archetype-picker-deck-key-value=\"abc123\""
  end
end
