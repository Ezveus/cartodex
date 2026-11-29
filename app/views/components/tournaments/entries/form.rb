module Tournaments
  module Entries
    class Form < ApplicationComponent
      def initialize(tournament:, entry:, decks:, tournament_profiles:, version_prompt: nil, versions: [], periods: {})
        @tournament = tournament
        @entry = entry
        @decks = decks
        @tournament_profiles = tournament_profiles
        @version_prompt = version_prompt
        # Array(): a controller that renders this form from a path which never assigned
        # @entry_versions passes nil, and the form should lose a field rather than raise.
        @versions = Array(versions)
        @periods = periods || {}
      end

      def view_template
        # An explicit url: — the route resource is `entries` while the model is TournamentEntry,
        # so polymorphic form_with would build tournament_tournament_entries_path.
        form_with(model: @entry, url: form_url, class: "deck-form") do |f|
          render Ui::FormErrors.new(resource: @entry)

          # One is filling in a placement and needs to see in what. Read-only: the event's own
          # fields are edited from its fiche, by whoever catalogued it.
          p(class: "form-hint") do
            plain "#{@tournament.name} — "
            plain localize(@tournament.date, format: :long)
          end

          version_prompt if @version_prompt

          render Ui::FormGroup.new do
            f.label :deck_id, "Deck", class: "form-label"
            f.collection_select :deck_id, @decks, :id, :name, {}, class: "form-input"
          end

          version_select(f) if @versions.any?

          participant_fields(f)

          render Ui::FormGroup.new do
            f.label :placement, "Final placement", class: "form-label"
            f.number_field :placement, class: "form-input", min: 1
          end

          render Ui::FormGroup.new(hint: cp_hint) do
            f.label :championship_points, "Championship Points", class: "form-label"
            f.number_field :championship_points, class: "form-input", min: 0
          end

          div(class: "form-actions deck-form-actions") do
            f.submit class: "btn btn-primary"
            link_to "Cancel", tournament_path(@tournament), class: "btn btn-secondary"
          end
        end
      end

      private

      # The server's question, not the form's: it is rendered only once a create came back
      # because the deck's list has changed since its latest version. `version_choice` is a
      # top-level param rather than an entry attribute, since it says which version to use —
      # possibly one that does not exist yet — and not a column of the entry. Required, so the
      # browser asks again instead of posting a choice-less form the server would only refuse.
      def version_prompt
        current = @version_prompt[:current]
        following = @version_prompt[:next]

        fieldset(class: "form-fieldset entry-version-prompt") do
          # The server's sentence, which says whether the cards, the format or only the pool moved.
          legend(class: "form-label") { @version_prompt[:message] }
          p(class: "form-hint") { "Which list did you play at this event?" }
          version_choice("new", "Create version #{following} from the current list")
          version_choice("current", "Attach to version #{current}")
        end
      end

      def version_choice(value, text)
        label(class: "form-check") do
          input(type: "radio", name: "version_choice", value: value, required: true)
          plain text
        end
      end

      # The versions of the deck the entry was saved with. Moving the entry moves every result
      # attached to it, which the hint says because nothing else on the page would.
      def version_select(form)
        render Ui::FormGroup.new(hint: "Its results move with it.") do
          form.label :deck_version_id, "Version", class: "form-label"
          form.select :deck_version_id,
            @versions.map { |version| [ DeckVersions::Labels.option(version, @periods[version.id]), version.id ] },
            {}, class: "form-input"
        end
      end

      def form_url
        return tournament_entries_path(@tournament) unless @entry.persisted?

        tournament_entry_path(@tournament, @entry)
      end

      # The profile select and the field it decides. When the selected profile's division size is
      # on the event, that number is the field (TournamentEntry#division_field) and the form says
      # so instead of asking; otherwise it asks for the participation's own count. Every option
      # carries the server's sentence for its profile, and entry_field_controller.js only copies
      # the selected one across on change — it computes nothing. The input is hidden, never
      # removed, so a stored fallback survives switching profiles back and forth.
      def participant_fields(form)
        resolved = @tournament.division_field_for(selected_profile)

        div(data: { controller: "entry-field" }) do
          render Ui::FormGroup.new do
            form.label :tournament_profile_id, "Tournament profile (optional)", class: "form-label"
            form.select :tournament_profile_id, profile_options, { include_blank: "— None —" },
              class: "form-input",
              data: { entry_field_target: "profile", action: "change->entry-field#toggle" }
          end

          render Ui::FormGroup.new(hidden: resolved.nil?, data: { entry_field_target: "resolved" }) do
            span(class: "form-label") { "Number of participants" }
            p(data: { entry_field_target: "summary" }) { resolved && summary_for(resolved) }
          end

          render Ui::FormGroup.new(hint: fallback_hint, hidden: !resolved.nil?, data: { entry_field_target: "input" }) do
            form.label :participant_count, "Number of participants", class: "form-label"
            form.number_field :participant_count, class: "form-input", min: 1
          end
        end
      end

      # [name, id, attributes] — the attributes only on a profile whose division size the event
      # holds; "— None —" and every other profile carry none, which is what shows the input.
      def profile_options
        @tournament_profiles.map do |profile|
          field = @tournament.division_field_for(profile)
          attributes = field ? { "data-field-summary" => summary_for(field) } : {}
          [ profile.player_name, profile.id, attributes ]
        end
      end

      # The selected profile, looked up among the reader's own. A refused submission re-renders
      # with whatever id was posted, a stranger's included (the model refuses it, but only after
      # the fact) — reading @entry.tournament_profile here printed that profile's age division.
      def selected_profile
        @tournament_profiles.find { |profile| profile.id == @entry.tournament_profile_id }
      end

      def summary_for(field)
        FieldSummary.new(tournament: @tournament, field: field).sentence
      end

      # About the input, which is the fallback: what the stored count means at this event's tier.
      def fallback_hint
        generic = "Your age division's field. Asked only when the event does not record it."
        count = @entry.participant_count
        return generic if count.blank?

        # Empty at a tier and season nobody sourced a structure or a CP table for.
        FieldSummary.new(tournament: @tournament, field: Tournament::DivisionField.new(count: count, division: nil)).structure.presence || generic
      end

      def cp_hint
        return "No sourced CP table for this event's season and tier — enter it by hand." if @tournament.cp_grid.nil?

        # Computed from the participation as saved: the profile select and the placement input move
        # live and this sentence does not, so it says which state it describes — and it is offered
        # only while the record *is* the saved state. A refused submission carries the posted
        # values, a stranger's profile id possibly among them.
        suggested = @entry.changed? ? nil : @entry.suggested_championship_points
        return "Reference CP depends on placement and division field — you can always override it." if suggested.nil?

        "Reference CP as saved (#{@entry.placement.ordinalize} place#{saved_profile_clause}): #{suggested} (indicative, editable)."
      end

      def saved_profile_clause
        profile = @entry.tournament_profile
        profile ? ", #{profile.player_name}" : ""
      end
    end
  end
end
