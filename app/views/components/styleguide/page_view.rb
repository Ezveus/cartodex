module Styleguide
  # Living reference for the Cartodex design system. Renders real UI
  # components and the actual CSS tokens (via var(--token)) so the page can
  # never drift from the code it documents.
  class PageView < ApplicationComponent
    NEUTRALS = [
      [ "Ink 900", "--ink-900" ], [ "Ink 700", "--ink-700" ], [ "Ink 500", "--ink-500" ],
      [ "Ink 300", "--ink-300" ], [ "Line", "--line" ], [ "Paper", "--paper" ], [ "Surface", "--surface" ]
    ].freeze

    BRAND = [
      [ "Flare — action", "--flare" ], [ "Flare ink — hover", "--flare-ink" ], [ "Water strong", "--water-strong" ]
    ].freeze

    # [French label, energy type] — slug is the downcased type, colour token
    # comes from Card::TYPE_TOKENS (the single source of truth).
    ENERGIES = [
      [ "Plante", "Grass" ], [ "Feu", "Fire" ], [ "Eau", "Water" ], [ "Foudre", "Lightning" ],
      [ "Combat", "Fighting" ], [ "Psy", "Psychic" ], [ "Obscurité", "Darkness" ], [ "Métal", "Metal" ],
      [ "Fée", "Fairy" ], [ "Dragon", "Dragon" ], [ "Incolore", "Colorless" ]
    ].freeze

    RESULTS = [
      [ "win", "Victoire" ], [ "loss", "Défaite" ], [ "draw", "Nul" ], [ "timeout", "Temps écoulé" ],
      [ "bye", "Exempt" ]
    ].freeze

    TYPE_SCALE = [
      [ "Display / 3xl · 800", "sg-ts-3xl", "Charizard ex — Pidgeot" ],
      [ "Display / 2xl · 700", "sg-ts-2xl", "Mes decks compétitifs" ],
      [ "Display / xl · 700", "sg-ts-xl", "Détail de l'archétype" ],
      [ "Body / base · 400", "sg-ts-base", "Suis tes matchups et exporte vers le format tournoi." ],
      [ "Body / sm · 400", "sg-ts-sm", "Dernière mise à jour il y a 2 heures · BO3" ],
      [ "Mono / sm", "sg-ts-mono", "PAF 054/091 · 67.5% WR" ]
    ].freeze

    def view_template
      content_for(:title) { "Styleguide — Cartodex" }

      div(class: "sg") do
        hero
        colors_section
        energy_section
        results_section
        typography_section
        buttons_section
        badges_section
        stats_section
        form_section
        spotlight_section
        navigation_section
        deck_card_section
        sharing_section
        deck_row_section
        standard_pool_section
        metagame_section
        settings_section
        tokens_section
      end
    end

    private

    def hero
      header(class: "sg-hero", style: "margin-bottom: 2rem") do
        span(class: "sg-tag") { "Design system · référence vivante" }
        h1 { "Cartodex" }
        p(class: "sg-lead") do
          plain "Le langage visuel de l'app : chrome ardoise, palette par type d'énergie, "
          plain "vernis holo. Cette page rend les composants et tokens réels — elle ne ment jamais."
        end
      end
    end

    def sg_section(eyebrow, title, lead = nil)
      div(class: "sg-section") do
        p(class: "sg-eyebrow") { eyebrow }
        h2 { title }
        p { lead } if lead
        yield
      end
    end

    def swatch(name, var)
      div(class: "sg-swatch") do
        div(class: "chip", style: "background: var(#{var})")
        div(class: "meta") do
          div(class: "name") { name }
          div(class: "val") { var }
        end
      end
    end

    def colors_section
      sg_section("Fondations", "Couleur") do
        p(class: "sg-eyebrow", style: "margin-top: 1rem") { "Neutres & chrome" }
        div(class: "sg-grid") { NEUTRALS.each { |name, var| swatch(name, var) } }
        p(class: "sg-eyebrow", style: "margin-top: 1.5rem") { "Marque" }
        div(class: "sg-grid") { BRAND.each { |name, var| swatch(name, var) } }
      end
    end

    def energy_section
      sg_section("Signature", "Palette par type d'énergie",
              "L'accent n'est pas une couleur unique : c'est le système de types du jeu. Les badges d'archétype en héritent.") do
        div(class: "sg-row") { ENERGIES.each { |label, type| energy_badge(label, type) } }
        div(class: "sg-grid") do
          ENERGIES.each { |label, type| swatch("#{label} / #{type}", "--#{Card::TYPE_TOKENS[type]}") }
        end
      end
    end

    def energy_badge(label, type)
      span(class: "badge badge-energy badge-#{type.downcase}") do
        span(class: "badge-pip")
        plain label
      end
    end

    def results_section
      sg_section("Sémantique", "Résultats de match",
              "Couleurs sémantiques, distinctes de l'accent. Rendues via le composant Ui::StatusBadge.") do
        div(class: "sg-row") do
          RESULTS.each { |status, label| render Ui::StatusBadge.new(status: status, label: label) }
        end
      end
    end

    def typography_section
      sg_section("Fondations", "Typographie",
              "Archivo (display), IBM Plex Sans (corps), IBM Plex Mono (données). Auto-hébergées en woff2.") do
        TYPE_SCALE.each do |tag, klass, sample|
          div(class: "sg-type-row") do
            span(class: "tag") { tag }
            span(class: klass) { sample }
          end
        end
      end
    end

    def buttons_section
      sg_section("Composants", "Boutons") do
        div(class: "sg-row") do
          render Ui::Button.new(label: "Importer un deck", variant: :primary, href: "#")
          render Ui::Button.new(label: "Comparer", variant: :secondary, href: "#")
          render Ui::Button.new(label: "Supprimer", variant: :danger, href: "#")
        end
      end
    end

    def badges_section
      sg_section("Composants", "Badges", "Deux rangées de badges, pas une seule : " \
              "Decks::ClassificationBadges (dont « Shared ») est réservé aux vues du " \
              "propriétaire ; Decks::PublicBadges — format et archétype seulement — est ce " \
              "qu'une surface publique montre.") do
        div(class: "sg-row") do
          span(class: "badge badge-format") { "Standard" }
          energy_badge("Charizard ex", "Fire")
          span(class: "badge badge-archetype") { "Archétype (repli sans type)" }
          span(class: "badge badge-warning") { "Proxies" }
          span(class: "badge") { "Shared" }
        end
        p(class: "sg-eyebrow", style: "margin-top: 1.5rem") { "Ui::ArchetypeBadge" }
        div(class: "sg-row") { render Ui::ArchetypeBadge.new(archetype: sg_sample_archetype) }
        p(class: "sg-eyebrow", style: "margin-top: 1.5rem") { "Decks::PublicBadges" }
        div(class: "sg-row") { render Decks::PublicBadges.new(deck: sg_sample_deck, linked: true) }
      end
    end

    def stats_section
      sg_section("Composants", "Statistiques", "Composant Ui::Stat — chiffres en Archivo tabulaire.") do
        div(class: "sg-row", style: "gap: 2.5rem") do
          render Ui::Stat.new(value: "68%", label: "Win rate")
          render Ui::Stat.new(value: "42", label: "Matchs")
          render Ui::Stat.new(value: "14", label: "Decks")
        end
      end
    end

    def form_section
      sg_section("Composants", "Champ de formulaire") do
        div(class: "sg-stack") do
          div(class: "form-group", style: "margin: 0") do
            label(class: "form-label", for: "sg-name") { "Nom du deck" }
            input(class: "form-input", id: "sg-name", type: "text", value: "Raging Bolt — Ogerpon")
            span(class: "form-hint") { "Auto-détecté depuis la liste importée." }
          end
          # Le vrai Ui::FilterSelect, celui des deux index de decks. Cards::IndexView garde
          # le sien : il se style en .cards-search-select, c'est une variante et non une copie.
          render Ui::FilterSelect.new(
            name: :format, selected: "standard",
            options: [ [ "Tous les formats", "" ] ] + Deck::FORMAT_LABELS.map { |value, label| [ label, value ] }
          )
        end
      end
    end

    # Renders the real components with a hand-built Result, so the reference can't drift from the
    # spotlight the dashboard ships. The panel is forced open — on the dashboard, Stimulus opens it.
    #
    # ResultsList, not ResultsView: the latter wraps everything in turbo_frame_tag(FRAME_ID), and
    # Search::Spotlight above already put one of those on this page. Two elements with the same id
    # is the exact bug StyleguideControllerTest guards against for the MCP panels.
    def spotlight_section
      sg_section("Composants", "Recherche spotlight",
              "Champ de recherche global : panneau flottant, résultats groupés par type. " \
              "Inline sur le dashboard et ici, dans un <dialog> ailleurs — jamais les deux sur " \
              "une même page, le panneau étant une frame Turbo adressée par id.") do
        div(class: "sg-spotlight-demo") do
          render Search::Spotlight.new
          div(class: "spotlight-panel spotlight-panel-open") do
            render Search::ResultsList.new(results: sg_spotlight_results)
          end
        end

        # The shipped button, not a copy of its markup — same rule as the spotlight above. It is
        # live: this page has an inline field, so clicking it focuses that field rather than
        # opening a dialog, which is exactly the behaviour being documented.
        p do
          plain "Le déclencheur de la navbar (⌘K / « / »). Sans overlay sur la page, il donne le "
          plain "focus au champ déjà affiché."
        end
        div(class: "sg-row sg-search-trigger-demo") { render Ui::SearchTrigger.new }
      end
    end

    # The mark and the grouped entry, both shipped components rather than copies of their markup.
    # They sit on a dark strip because that is the only ground either of them ever has: the group's
    # colours come from the dark-navbar layer, which — unlike the search trigger's, deliberately
    # scoped to `.navbar` — is unscoped, so on paper the trigger would be ink-200 on white.
    def navigation_section
      sg_section("Composants", "Navigation",
              "La marque et l'entrée groupée. Au-dessus de 768px l'entrée est un bouton qui " \
              "déplie son panneau ; en dessous, le bouton disparaît, un titre de section portant " \
              "le même libellé prend sa place et le panneau devient une simple section du tiroir, " \
              "déjà ouverte — la bascule est entièrement en CSS, aucun JS ne connaît le point de " \
              "rupture.") do
        div(class: "sg-nav-demo") do
          # Three sizes of one drawing. The mat is --ink-700 rather than the mark's own #0E1320,
          # which is exactly the bar's background: served as a file, the logo's body vanishes.
          render Ui::Logo.new(size: 26)
          render Ui::Logo.new(size: 40)
          render Ui::Logo.new(size: 64)
        end

        p { "L'entrée groupée est vivante : cliquez-la." }

        div(class: "sg-nav-demo") do
          # `id:` must not collide with the navbar's own groups on this page — that is what
          # StyleguideControllerTest's page-wide id assertion is for.
          render Ui::NavGroup.new(
            label: "Decks", id: "styleguide", active_section: "decks",
            entries: [
              [ "My decks", "#", %w[decks] ],
              [ "Shared decks", "#", %w[shared_decks] ]
            ]
          )
        end
      end
    end

    # Plain in-memory records (never persisted), like sg_settings_user_with_token above: this page
    # never touches the database. The keys are what the path helpers need (deck_path builds from
    # to_param, which reads key); nothing is saved.
    def sg_spotlight_results
      Search::Global::Result.new(
        query: "ogerpon",
        decks: [
          Deck.new(id: 1, key: "sg-ogerpon-toolbox", name: "Ogerpon Toolbox", format: "standard",
                   archetype: Archetype.new(name: "Teal Mask Ogerpon ex",
                                            slug: "teal-mask-ogerpon-ex")),
          Deck.new(id: 2, key: "sg-tuesday-list", name: "Tuesday List", format: "glc")
        ],
        deck_total: 4,
        cards: [
          Card.new(id: 1, name: "Teal Mask Ogerpon ex", set_name: "TWM", set_number: "25"),
          Card.new(id: 2, name: "Ogerpon", set_name: "SVI", set_number: "211")
        ],
        card_total: 9,
        tournaments: [
          Tournament.new(id: 1, name: "Ogerpon Open", date: Date.new(2026, 4, 12), tier: "league_cup")
        ],
        tournament_total: 1,
        shared_decks: [
          Deck.new(id: 3, key: "sg-zoroark-box", name: "Zoroark Box", format: "standard",
                   archetype: Archetype.new(name: "Zoroark Control", slug: "zoroark-control"))
        ],
        shared_deck_total: 1,
        # The fifth group. Its rows print both member cards' printing_labels, so the sample
        # archetype carries real Card objects rather than a bare name.
        archetypes: [
          Archetype.new(id: 1, name: "Teal Mask Ogerpon ex", slug: "teal-mask-ogerpon-ex",
                        primary_card: Card.new(name: "Teal Mask Ogerpon ex",
                                               set_name: "TWM", set_number: "25"))
        ],
        archetype_total: 1
      )
    end

    def deck_card_section
      sg_section("Signature", "Carte de deck",
              "Bande de type en tête (dégradé si bi-type). Le vernis holo et la pastille ★ sont réservés aux decks « hot » — survole la seconde carte.") do
        div(class: "sg-deckdemo") do
          demo_deck("Charizard ex", "Charizard ex", "Fire",
                    "linear-gradient(90deg, var(--fire), var(--bolt))")
          demo_deck("Chien-Pao ex", "Chien-Pao / Baxcalibur", "Water",
                    "linear-gradient(90deg, var(--water), var(--psychic))", hot: "★ 72%")
        end
      end
    end

    def demo_deck(name, archetype, type, stripe, hot: nil)
      item_class = hot ? "deck-item is-foil" : "deck-item"
      div(class: item_class) do
        div(class: "deck-foil-sheen", aria_hidden: "true") if hot
        span(class: "deck-hot-flag") { hot } if hot
        div(class: "deck-stripe", style: "background: #{stripe}")
        div(class: "deck-item-link", style: "padding-left: 0") do
          h2(style: "padding-left: 0") { name }
          div(class: "deck-badges") do
            span(class: "badge badge-format") { "Standard" }
            energy_badge(archetype, type)
          end
          p(class: "deck-card-count") { "60 cards" }
        end
      end
    end

    # Ui::ArchetypeBadge and Decks::PublicBadges above render a sample deck outside a full share
    # flow; this section shows the flow itself — the form Decks::ShareFrame renders and the
    # readonly link it reveals once shared. Wrapped disabled/inert like the MCP token panels
    # below: the form posts to a real route, and the sample deck is not a row this page may
    # accidentally write to.
    def sharing_section
      sg_section("Composants", "Partage",
              "Decks::ShareFrame : le contenu du dialogue de partage, et ce que PATCH " \
              "/decks/:key/share re-rend une fois le deck partagé.") do
        settings_panel do
          render Decks::ShareFrame.new(deck: sg_sample_deck)
        end
      end
    end

    # Carries a slug for the reason sg_sample_deck carries a key: Archetype#to_param is the
    # slug, a callback has not run on an unpersisted record, and Decks::PublicBadges is rendered
    # `linked: true` below — the variant a shared deck's own page ships, and the one that builds
    # archetype_path — so this would raise without one.
    def sg_sample_archetype
      Archetype.new(name: "Charizard ex", slug: "charizard-ex",
                    primary_card: Card.new(type_symbol: "Fire"))
    end

    # Unpersisted, like every other stand-in on this page, but carries a key — the styleguide's
    # sample decks have done so since Stage 1, and both Decks::PublicBadges' link target and
    # Decks::ShareFrame's share_deck_path/deck_url need one to build from.
    def sg_sample_deck
      Deck.new(id: 99, key: "sg-share-sample", name: "Charizard ex — Pidgeot", format: "standard",
               shared: true, archetype: sg_sample_archetype)
    end

    # The real Decks::FingerprintRow, rendered expanded from hand-made state structs rather than a
    # deck — Decks::FingerprintStates would need a user, a deck and the catalogue, and what this
    # shows is presentation. The case is the one the row was built for: Boss's Orders split 2× MEG
    # 114 + 1× PAL 172, a third printing owned at 0 copies and two more behind "Other printings".
    # That list is rendered here (`others: :rendered`), there being no deck to fetch it from.
    def deck_row_section
      sg_section("Composants", "Ligne de deck",
              "Une ligne par carte, quel que soit le nombre d'impressions jouées. Dépliée : les " \
              "impressions du deck, puis celles possédées à 0 exemplaire, puis « Other printings » pour " \
              "les autres, que la page charge à la première ouverture. ⇄ déplace un exemplaire vers " \
              "cette impression depuis celle qui compte le plus de proxys.") do
        div(class: "sg-deck-row-demo") do
          ul(class: "deck-card-list") do
            render Decks::FingerprintRow.new(state: sg_deck_row_state, deck: sg_deck_row_deck, expanded: true,
                                             others: :rendered)
          end
        end
      end
    end

    def sg_deck_row_deck = Deck.new(key: "sg-deck-row", physical: true)

    def sg_deck_row_state
      cards = [ [ 9101, "MEG", "114" ], [ 9102, "PAL", "172" ], [ 9103, "PAL", "265" ],
                [ 9104, "BRS", "132" ], [ 9105, "SVI", "248" ] ].map do |id, set_name, set_number|
        Card.new(id: id, name: "Boss's Orders", card_type: "Trainer", subtype: "Supporter",
                 set_name: set_name, set_number: set_number)
      end
      meg, pal, owned, *others = cards

      printings = [
        sg_printing(meg, :deck, quantity: 2, owned_copies: 2, owned: 2, available: 2, move_from: pal),
        sg_printing(pal, :deck, quantity: 1, owned_copies: 0, owned: 0, available: 0, move_from: meg,
                    can_add_to_collection: true),
        sg_printing(owned, :owned, owned: 1, available: 1, move_from: meg),
        *others.map { |card| sg_printing(card, :other, move_from: meg) }
      ]
      Decks::FingerprintStates::State.new(key: "sg-bosss-orders", name: "Boss's Orders", card_type: "Trainer",
                                          subtype: "Supporter", display_card: meg, printings: printings)
    end

    def sg_printing(card, group, quantity: 0, owned_copies: 0, owned: 0, available: 0, move_from: nil,
                    can_add_to_collection: false)
      Decks::FingerprintStates::PrintingState.new(
        card: card, group: group, quantity: quantity, owned_copies: owned_copies,
        proxies: quantity - owned_copies, owned: owned, available: available,
        max_owned: [ quantity, available ].min, over_allocated: false, move_from: move_from,
        can_add_to_collection: can_add_to_collection
      )
    end

    # Rendered from the real component rather than from hand-written markup: it needs only two
    # pools and something that answers `persisted?`. Rendering the real thing is
    # what stops the styleguide drifting from it — and both branches are shown, because the
    # component chooses between them by comparing the pools' release dates and neither string
    # may name a record type.
    def standard_pool_section
      sg_section("Composants", "Ancre Standard périmée",
              "Standard tourne, et l'ancre d'un deck est épinglée : rien ne la déplace tout seul. " \
              "Ui::StandardPoolNotice est donc le seul moment où l'utilisateur apprend qu'un Standard " \
              "plus récent existe. Purement informatif — aucun champ n'est écrit.") do
        div(class: "sg-stack") do
          render Ui::StandardPoolNotice.new(
            record: notice_stand_in(pool(1, "TEF", "CRI", "2026-05-22")),
            expected: pool(2, "TEF", "PBL", "2026-07-17")
          )
          render Ui::StandardPoolNotice.new(
            record: notice_stand_in(pool(3, "TEF", "PBL", "2026-07-17")),
            expected: pool(4, "SVI", "PFL", "2025-11-14")
          )
        end
      end
    end

    # An archetype's card report, rendered from the real components and the service's real Structs
    # — no copied markup: the proportion bar and the row-with-sub-rows are the only two shapes
    # this page adds to the system, and a frozen copy here would start lying at the first edit.
    #
    # The two rows shown are the two cases that matter. The first is "fixed": played by every
    # list, always in the same number. The second is a name split across three printings — the
    # figures are the ones measured in production on Hoothoot — whose shares total 111.9%, which
    # is exactly what the note under the sub-rows says out loud: they are not a decomposition of
    # the total.
    def metagame_section
      sg_section("Composants", "Rapport de cartes d'un archétype",
              "Chaque ligne dit à quelle fréquence une carte est jouée et en combien " \
              "d'exemplaires. Les pourcentages portent sur l'échantillon choisi au-dessus — " \
              "jamais sur le champ d'un tournoi, que la base ne voit pas.") do
        div(class: "sg-stack") do
          # Inert like the settings panels further down: the form is a real GET to /archetypes/6,
          # and changing the sample from the styleguide would navigate away from it.
          settings_panel { render Archetypes::SampleSelector.new(scope: sg_metagame_scope) }
          render Archetypes::CategorySection.new(category: sg_category)
        end
      end
    end

    # A deliberately tiny sample: this is the default view of a freshly imported archetype, and so
    # the state in which the warning notice has to be visible. It also carries both axes, since
    # two selects side by side is the state that cannot otherwise be seen — a real archetype needs
    # two pools *and* both venues to render it, which is 9 of the 48 in production.
    #
    # The Struct is built by keyword and carries exactly the members it has. A stand-in that
    # drifts does **not** fail loudly in the direction that matters: `Struct.new(keyword_init:
    # true)` raises `ArgumentError` on an *extra* keyword but stores `nil` for a *missing* one
    # (measured), so a member added to the Result and forgotten here renders a silently reduced
    # styleguide with every test green. StyleguideControllerTest therefore asserts the venue
    # select is present rather than trusting the raise.
    #
    # Three of the values exist only to make something render: `unpooled: true` for the pool note,
    # an `online_lists_count` short of `lists_count` for the online one — the sentence naming how
    # much of a sample is online play rather than paper — and `venue_selectable: true` for the
    # second select.
    def sg_metagame_scope
      Archetypes::MetagameScope::Result.new(
        archetype: Archetype.new(id: 6, name: "Raging Bolt ex / Teal Mask Ogerpon ex",
                                 slug: "raging-bolt-ex-teal-mask-ogerpon-ex"),
        standings: nil, listed_standings: nil,
        pool: StandardPool.new(id: 9), lists_count: 3, online_lists_count: 2,
        unpooled: true, unpooled_in_sample: true, all_formats_lists_count: 93,
        options: [
          Archetypes::MetagameScope::Option.new(value: "9", label: "TEF-PBL — 3 lists", lists_count: 3),
          Archetypes::MetagameScope::Option.new(value: "8", label: "TEF-CRI — 22 lists", lists_count: 22),
          Archetypes::MetagameScope::Option.new(value: Archetypes::MetagameScope::ALL,
                                                label: "All formats — 93 lists", lists_count: 93)
        ],
        venue: :all, venue_selectable: true,
        venue_options: [
          Archetypes::MetagameScope::Option.new(value: "all", label: "All — 3 lists", lists_count: 3),
          Archetypes::MetagameScope::Option.new(value: "paper", label: "Paper — 1 list", lists_count: 1),
          Archetypes::MetagameScope::Option.new(value: "online", label: "Online — 2 lists", lists_count: 2)
        ]
      )
    end

    # Rendered as a whole section rather than as two bare rows, so that the heading's own two
    # figures — the card count and the copies a list plays of the category — have somewhere to
    # show. `copies_per_list` carries the measured TEF-PBL Pokémon totals over 16 lists, which is
    # what makes the heading read "17-20 copies · most often 20" rather than a settled number: a
    # range and a mode are the shape this component has to be shown in.
    def sg_category
      Archetypes::CardStats::CategoryGroup.new(
        key: :pokemon, label: "Pokémon", name_groups: [ sg_fixed_group, sg_split_group ],
        copies_per_list: [ 17, 18, 18, 19, 19, 19, 19, 20, 20, 20, 20, 20, 20, 20, 20, 20 ]
      )
    end

    def sg_fixed_group
      entry = sg_entry("Raging Bolt ex", "PRE", "166", 68, 100.0, 1, 1, [ 1 ], core: true,
                       labels: [ sg_label ])
      Archetypes::CardStats::NameGroup.new(name: "Raging Bolt ex", inclusion_count: 68,
                                           inclusion_pct: 100.0, entries: [ entry ])
    end

    def sg_split_group
      Archetypes::CardStats::NameGroup.new(
        name: "Hoothoot", inclusion_count: 68, inclusion_pct: 73.1,
        entries: [
          sg_entry("Hoothoot", "SCR", "114", 65, 69.9, 2, 3, [ 2 ]),
          sg_entry("Hoothoot", "PRE", "77", 37, 39.8, 1, 2, [ 1 ]),
          sg_entry("Hoothoot", "TEF", "126", 2, 2.2, 1, 3, [ 1, 3 ])
        ]
      )
    end

    def sg_entry(name, set_name, set_number, count, pct, min, max, modes, core: false, labels: [])
      Archetypes::CardStats::Entry.new(
        # A **negative** id, and that is the whole point. The row now names the printing and links
        # to it, and `url_helpers.card_path` raises UrlGenerationError on an unpersisted record —
        # so the stub needs one. Any plausible id names a real card: measured, `id: 1` is
        # Spinarak (POR 1) and deriving it from the set number sent "Raging Bolt ex (PRE 166)" to
        # Fletchling (POR 66), which is worse than linking nowhere on the one page whose purpose
        # is to be browsed. Negative routes fine, resolves to nothing, and cannot collide.
        card: Card.new(id: -set_number.to_i, name: name, set_name: set_name,
                       set_number: set_number),
        fingerprint: "sg-#{set_name}-#{set_number}", inclusion_count: count, inclusion_pct: pct,
        min_copies: min, max_copies: max, modes: modes, core: core, labels: labels
      )
    end

    # Unpersisted: .archetype-card-label is a component style like any other badge on this page,
    # and docs/architecture/frontend.md's design-system section asks for one here the moment
    # it exists in the app.
    def sg_label
      CardLabel.new(slug: "ace-spec", name: "ACE SPEC", family: "type", position: 10,
                    description: "A deck may hold at most one.")
    end

    def pool(id, first, last, released_on)
      StandardPool.new(
        id: id, released_on: released_on,
        first_card_set: CardSet.new(code: first), last_card_set: CardSet.new(code: last)
      )
    end

    # The notice refuses to render on an unsaved record — there is nothing to be stale about on
    # a creation form — so a plain Deck.new would show nothing here.
    def notice_stand_in(anchor)
      Struct.new(:standard_pool) do
        def persisted? = true
        def standard_pool_id = standard_pool.id
      end.new(anchor)
    end

    # A 24-char placeholder in the shape of the real token (base58, no
    # spaces) — long enough to exercise the wrap/scroll behaviour without
    # ever being a value that could authenticate anything.
    PLACEHOLDER_TOKEN = "K7mQ2xVdN9wZaB4tRc6jHfLp".freeze

    def settings_section
      sg_section("Composants", "Jeton MCP",
              "Panneau de /settings : callout de révélation à fort contraste, paires libellé/valeur, " \
              "et wrap forcé sur le jeton et l'extrait de configuration.") do
        div(class: "sg-stack", style: "max-width: 640px; gap: 1.5rem") do
          # Both panels below point their forms at the real mcp_token_path.
          # Without this wrapper, clicking "Generate"/"Rotate"/"Revoke" here
          # would mutate the signed-in developer's actual MCP token. `disabled`
          # kills form submission and `inert` kills all pointer/keyboard
          # interaction (including the Copy button), while the markup still
          # renders exactly as it does on /settings.
          # Distinct dom_ids: two panels on one page would otherwise share the
          # `mcp-token` root id and the `lifetime` field id, so the second
          # panel's label would focus the first panel's select.
          settings_panel do
            render Settings::McpTokenSection.new(user: sg_settings_user_without_token, dom_id: "sg-mcp-token-empty")
          end
          settings_panel do
            render Settings::McpTokenSection.new(
              user: sg_settings_user_with_token, raw_token: PLACEHOLDER_TOKEN, dom_id: "sg-mcp-token-revealed"
            )
          end
          # Unpersisted user (id nil): the section's query can never match a
          # real Doorkeeper::AccessToken row, so this renders the empty state
          # without needing fixtures.
          settings_panel do
            render Settings::ConnectedAppsSection.new(user: sg_settings_user_without_token)
          end
        end
      end
    end

    def settings_panel(&block)
      fieldset(disabled: true, inert: true, style: "border: 0; margin: 0; padding: 0; min-width: 0", &block)
    end

    # Plain in-memory users (never persisted) so this page never touches the
    # database and can never leak a real token.
    def sg_settings_user_without_token
      User.new
    end

    def sg_settings_user_with_token
      User.new(
        api_token_digest: "placeholder-digest",
        api_token_created_at: 45.days.ago,
        api_token_expires_at: 45.days.from_now,
        api_token_last_used_at: 3.hours.ago
      )
    end

    def tokens_section
      sg_section("Tokens", "Élévation, rayons & espacement") do
        div(class: "sg-tokens") do
          %w[--e1 --e2 --e3].each_with_index do |var, i|
            label = [ "repos", "carte", "modale" ][i]
            code { var }
            div(class: "box", style: "box-shadow: var(#{var}); border: none")
            span { "élévation #{label}" }
          end
        end
        p(style: "margin-top: 1.25rem; color: var(--ink-500); font-size: 0.9rem") do
          plain "Rayons : 5px (contrôles), 8px (cartes), 12px (modales). "
          plain "Espacement sur un rythme de 4px (0.25 / 0.5 / 0.75 / 1 / 1.5 / 2 rem)."
        end
      end
    end
  end
end
