require "test_helper"

# The one state of the projection no official field reaches — paid places covering the whole field,
# so the line is 0 wins — rendered from a hand-built Result, the way Cards::UsageSectionTest renders
# its nodes, through ApplicationController.renderer because the component resolves a route.
class Tournaments::Entries::ProjectionSectionTest < ActiveSupport::TestCase
  test "a field paid all the way down says every record is in, with no bracket below" do
    swiss = Tournaments::SwissProjection.new(field: 8, rounds: 3, paid_depth: 8)
    projection = Tournaments::EntryProjection::Result.new(
      swiss:, points: 0, record: [ 0, 0, 0 ], rounds_played: 0, missing_rounds: [], extra_rounds: 0,
      win_rate: 50, win_rate_error: nil
    )
    entry = tournament_entries(:one)

    html = ApplicationController.renderer.render(
      Tournaments::Entries::ProjectionSection.new(projection:, tournament: entry.tournament, entry:), layout: false
    )
    cells = Nokogiri::HTML5(html).css(".data-table-cell").map { |cell| cell.text.strip }

    assert_includes cells, "Every record: the paid places cover the whole field."
    assert_includes cells, "Nothing: 0 pts already reaches the line."
  end
end
