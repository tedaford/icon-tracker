require "test_helper"

class VisitTest < ActiveSupport::TestCase
  test "end date cannot precede start date" do
    visit = visits(:upcoming)
    visit.ends_on = visit.starts_on - 1
    assert_not visit.valid?
  end

  test "details stay hidden until details_public_at" do
    assert_not visits(:details_hidden).details_public?
    assert visits(:details_hidden).details_public?(34.days.from_now)
    assert visits(:upcoming).details_public?
  end

  test "edits are recorded in the audit trail" do
    assert_difference -> { visits(:upcoming).versions.count } do
      visits(:upcoming).update!(notes: "Changed")
    end
  end
end
