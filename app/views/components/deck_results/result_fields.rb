module DeckResults
  # Shared form fields for logging/editing a deck result: the participation it was played at and
  # its round, a BO1/BO3 format toggle, the overall result buttons, a per-game score selector for
  # BO3, and — passed as a block — the opponent fields, which each form renders its own way.
  #
  # The participation and the round live here rather than beside the opponent because the Bye
  # button and the round field both depend on the selection, and the `match-result` Stimulus
  # controller has to see all of them: Bye and the round are offered only while a participation is
  # picked, and a bye hides the format, the score and the opponent (`byeHidden`). Everything that
  # controller toggles is rendered here in the state it would set, so the first paint agrees.
  #
  # Renders named inputs (`deck_result[…]`) so it submits naturally inside a Rails form and can
  # also be read by the result modal's JS.
  class ResultFields < ApplicationComponent
    # `entries` are the deck's participations, already ordered (Decks::ResultModal and EditView
    # sort them the same way); `next_rounds` is DeckResult.next_rounds over the deck's results.
    def initialize(result: nil, entries: [], next_rounds: {})
      @result = result
      @entries = entries
      @next_rounds = next_rounds
    end

    def view_template(&opponent)
      div(class: "result-fields", data: { controller: "match-result" }) do
        input(type: "hidden", name: "deck_result[match_format]", value: match_format,
          data: { match_result_target: "matchFormatInput" })
        input(type: "hidden", name: "deck_result[result]", value: @result&.result,
          data: { match_result_target: "resultInput" })
        input(type: "hidden", name: "deck_result[score]", value: score,
          data: { match_result_target: "scoreInput" })

        tournament_group
        round_group
        format_buttons
        result_buttons
        score_section
        div(class: "result-opponent-fields", hidden: bye?, data: { match_result_target: "byeHidden" }, &opponent) if opponent
      end
    end

    private

    def match_format
      @result&.match_format.presence || "bo1"
    end

    def score
      @result&.score.to_s
    end

    def bye? = @result&.bye? || false

    def entry_selected? = @result&.tournament_entry_id.present?

    # What a participation's option offers when picked. The result's own participation, as saved,
    # offers the round the result already holds: re-picking it after switching away must give the
    # result its round back, not move it to the participation's next free one.
    def rounds
      own = @result&.tournament_entry_id_in_database
      return @next_rounds unless own && @result.round_in_database

      @next_rounds.merge(own => @result.round_in_database)
    end

    # Absent with no participation to pick: a select offering only "None" says nothing.
    def tournament_group
      return if @entries.empty?

      offered = rounds
      render Ui::FormGroup.new(label: "Tournament (optional)", field_name: "deck_result_tournament_entry_id") do
        select(id: "deck_result_tournament_entry_id", name: "deck_result[tournament_entry_id]", class: "form-input",
          data: { match_result_target: "entrySelect", action: "change->match-result#selectEntry" }) do
          option(value: "") { "— None —" }
          @entries.each do |entry|
            option(value: entry.id, selected: entry.id == @result&.tournament_entry_id,
              data: { next_round: offered.fetch(entry.id, 1) }) { entry.picker_label }
          end
        end
      end
    end

    # Hidden rather than absent while no participation is picked: the controller shows it on a
    # selection, and the model clears a round posted without a participation.
    def round_group
      return if @entries.empty?

      render Ui::FormGroup.new(label: "Round", field_name: "deck_result_round", hidden: !entry_selected?,
        data: { match_result_target: "roundGroup" }) do
        input(type: "number", id: "deck_result_round", name: "deck_result[round]", min: 1, max: DeckResult::MAX_ROUND, step: 1,
          value: @result&.round, class: "form-input", data: { match_result_target: "roundInput" })
      end
    end

    def format_buttons
      render Ui::FormGroup.new(label: "Match format", hidden: bye?, data: { match_result_target: "byeHidden" }) do
        div(class: "result-type-buttons match-format-buttons") do
          DeckResult::MATCH_FORMATS.each do |fmt|
            button(
              type: "button",
              class: "result-type-btn match-format-btn#{" active" if fmt == match_format}",
              data: { format: fmt, action: "match-result#selectFormat", match_result_target: "formatBtn" }
            ) { fmt.upcase }
          end
        end
      end
    end

    # Bye is a resultBtn like the others, and also the byeButton the controller shows only while a
    # participation is picked: the model refuses a bye outside one.
    def result_buttons
      render Ui::FormGroup.new(label: "Result") do
        div(class: "result-type-buttons", data: { match_result_target: "resultButtons" }) do
          DeckResult::RESULTS.each do |r|
            bye_button = r == DeckResult::BYE
            button(
              type: "button",
              class: "result-type-btn result-#{r}#{" active" if r == @result&.result}",
              hidden: bye_button && !entry_selected?,
              data: { result: r, action: "match-result#selectResult",
                      match_result_target: bye_button ? "resultBtn byeButton" : "resultBtn" }
            ) { r.capitalize }
          end
        end
      end
    end

    def score_section
      visible = match_format == "bo3"
      games = score.chars

      div(class: "match-score-section", hidden: bye?, data: { match_result_target: "scoreSection byeHidden" },
        style: ("display: none;" unless visible)) do
        p(class: "form-label") { "Score (optional)" }
        3.times { |i| game_row(i, games[i]) }
        button(type: "button", class: "btn btn-secondary btn-sm match-score-clear",
          data: { action: "match-result#clearScore" }) { "Clear score" }
      end
    end

    def game_row(index, current)
      div(class: "match-score-row", data: { match_result_target: "gameRow" }) do
        span(class: "match-score-game-label") { "Game #{index + 1}" }
        DeckResult::GAME_OUTCOMES.each do |g|
          button(
            type: "button",
            title: GAME_TITLES[g],
            class: "result-type-btn match-game-btn game-#{g.downcase}#{" active" if g == current}",
            data: { game: g, game_index: index, action: "match-result#selectGame", match_result_target: "gameBtn" }
          ) { g }
        end
      end
    end

    GAME_TITLES = { "W" => "Win", "L" => "Loss", "T" => "Timeout", "D" => "Draw" }.freeze
  end
end
