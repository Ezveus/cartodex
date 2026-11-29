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

  test "a chance neither certain nor nil never reads 100.0 % or 0.0 %" do
    swiss = Tournaments::SwissProjection.new(field: 121, rounds: 7, paid_depth: 32)
    entry = tournament_entries(:one)
    chance = lambda do |points, rounds_played, win_rate|
      projection = Tournaments::EntryProjection::Result.new(
        swiss:, points:, record: [ 0, 0, 0 ], rounds_played:, missing_rounds: [], extra_rounds: 0,
        win_rate:, win_rate_error: nil
      )
      html = ApplicationController.renderer.render(
        Tournaments::Entries::ProjectionSection.new(projection:, tournament: entry.tournament, entry:), layout: false
      )
      Nokogiri::HTML5(html).at_css(".tournament-projection-chance").text
    end

    # 1 win needed in 6 at 99 %: 1 − 1/100^6.
    assert_equal "> 99.9 %", chance.call(12, 1, 99)
    # 5 wins needed in 7 at 1 %: about 2e-9.
    assert_equal "< 0.1 %", chance.call(0, 0, 1)
    assert_equal "10.9 %", chance.call(0, 1, 50)
  end
end
