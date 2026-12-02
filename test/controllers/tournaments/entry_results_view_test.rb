require "test_helper"

# The participation page's results table (#275): read in round order, with the round printed, and a
# bye offered for deletion rather than detachment — a bye only exists inside its participation, so
# the server refuses to detach one.
module Tournaments
  class EntryResultsViewTest < ActionDispatch::IntegrationTest
    include Devise::Test::IntegrationHelpers

    setup do
      @user = users(:one)
      @entry = tournament_entries(:one)
      @tournament = @entry.tournament
      @deck = @entry.deck
      @deck.deck_results.destroy_all
      sign_in @user
    end

    # Created so that played_at and id both disagree with the round: round 3 first and played
    # earliest, round 1 last and played latest. Only an order on the round lists 1, 2, 3.
    test "results are listed by round whatever their played_at and id, under a Round column" do
      third = result(round: 3, played_at: Time.zone.local(2026, 5, 1, 9))
      first = result(round: 1, played_at: Time.zone.local(2026, 5, 1, 15))
      second = result(round: 2, played_at: nil)

      get tournament_entry_path(@tournament, @entry)

      assert_response :success
      assert_equal "Round", css_select(".tournament-results .data-table-header .data-table-cell").first&.text&.strip
      assert_equal %w[1 2 3], result_rows.map { |row| row.css(".data-table-cell").first.text.strip }
      assert_equal [ first, second, third ].map { |r| detach_path(r) },
        result_rows.map { |row| row.at_css("form")["action"] }
    end

    test "a bye row offers Delete to the result itself, no Detach, a neutral Bye badge and no format" do
      result(round: 1, played_at: Time.zone.local(2026, 5, 1, 9))
      bye = @deck.deck_results.create!(result: "bye", tournament_entry: @entry, round: 2)

      get tournament_entry_path(@tournament, @entry)

      assert_response :success
      row = result_rows.last
      cells = row.css(".data-table-cell")
      assert_equal "Bye", row.css("span.badge.badge-neutral").text
      # Round, Date, Result, Match: the match is the fourth column.
      assert_equal "—", cells[3].text.strip
      assert_equal [ deck_deck_result_path(@deck, bye, return_to: "entry") ], row.css("form").map { |form| form["action"] }
      assert_equal "delete", row.at_css("form input[name=_method]")["value"]
      assert row.at_css("form[data-turbo-confirm]"), "a delete without a confirmation"
      assert_empty css_select("form[action='#{detach_path(bye)}']")
    end

    private

    def result(round:, played_at:)
      @deck.deck_results.create!(result: "win", tournament_entry: @entry, round: round, played_at: played_at)
    end

    def result_rows = css_select(".tournament-results .data-table-body .data-table-row")

    def detach_path(result) = detach_result_tournament_entry_path(@tournament, @entry, deck_result_id: result.id)
  end
end
