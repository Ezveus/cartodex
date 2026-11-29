require "test_helper"

# What the result fields look like before match_result_controller.js has run: the first paint has
# to agree with what the controller would set, or a bye's edit form flashes the opponent fields and
# a deck with no participation offers a Bye the model refuses.
class DeckResults::ResultFieldsTest < ActiveSupport::TestCase
  # The opponent fields arrive as a block, as both forms pass them.
  class Host < ApplicationComponent
    def initialize(**fields) = @fields = fields

    def view_template
      render(DeckResults::ResultFields.new(**@fields)) { input(type: "text", name: "opponent") }
    end
  end

  test "with no participation the Bye button is hidden and no round is offered" do
    page = render_fields(entries: [])

    bye = page.at_css("button[data-result='bye']")
    assert bye, "the Bye button is rendered, for the controller to show"
    assert bye.key?("hidden"), "a Bye offered with no participation would be refused"
    assert_includes bye["data-match-result-target"].split, "byeButton"
    assert_includes bye["data-match-result-target"].split, "resultBtn"
    assert_nil page.at_css("select[name='deck_result[tournament_entry_id]']"), "a select with only None to offer"
    assert_nil page.at_css("input[name='deck_result[round]']")
  end

  # The edit form of a result outside any participation, on a deck that has some: the select is
  # offered, the round is not until one is picked.
  test "with participations but none selected, the round is hidden" do
    entry = tournament_entries(:one)
    free = DeckResult.new(result: "win", match_format: "bo1")

    page = render_fields(result: free, entries: [ entry ], next_rounds: {})

    assert page.at_css("select[name='deck_result[tournament_entry_id]']")
    assert page.at_css("[data-match-result-target~='roundGroup']").key?("hidden")
    assert page.at_css("button[data-result='bye']").key?("hidden")
  end

  test "a bye hides the format, the score and the opponent at first paint" do
    entry = tournament_entries(:one)
    bye = DeckResult.new(result: "bye", match_format: "bo1", tournament_entry: entry, round: 2)

    page = render_fields(result: bye, entries: [ entry ], next_rounds: { entry.id => 3 })

    hidden_on_bye = page.css("[data-match-result-target~='byeHidden']")
    assert_equal 3, hidden_on_bye.size, "the format group, the score section and the opponent wrapper"
    hidden_on_bye.each { |element| assert element.key?("hidden"), "visible on a bye: #{element.to_html[0, 120]}" }
    assert hidden_on_bye.any? { |element| element.at_css("input[name='opponent']") }, "the block is not wrapped"
    assert_not page.at_css("button[data-result='bye']").key?("hidden")
    assert_not page.at_css("[data-match-result-target~='roundGroup']").key?("hidden")
  end

  test "a game result shows every bye-hidden element" do
    entry = tournament_entries(:one)
    win = DeckResult.new(result: "win", match_format: "bo1", tournament_entry: entry, round: 1)

    page = render_fields(result: win, entries: [ entry ])

    page.css("[data-match-result-target~='byeHidden']").each { |element| assert_not element.key?("hidden") }
  end

  private

  def render_fields(**fields)
    Nokogiri::HTML5.fragment(ApplicationController.renderer.render(Host.new(**fields), layout: false))
  end
end
