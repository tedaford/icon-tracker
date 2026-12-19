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

  test "a visit without a publish time keeps its details hidden" do
    visit = visits(:upcoming)
    visit.update!(details_public_at: nil)
    assert_not visit.details_public?
    assert_not visit.details_public?(10.years.from_now)
  end

  test "publish_details_now stamps the current time" do
    visit = visits(:details_hidden)
    freeze_time do
      visit.update!(publish_details_now: true)
      assert_equal Time.current, visit.details_public_at
      assert visit.details_public?
    end
  end

  test "publish_details_now leaves an earlier publish time alone" do
    visit = visits(:upcoming)
    published_at = visit.details_public_at
    visit.update!(publish_details_now: true)
    assert_equal published_at, visit.reload.details_public_at
  end

  test "the date range reads naturally in English and in Russian" do
    cases = {
      [ "2026-10-01", "2026-10-01" ] => [ "October 1, 2026", "1 октября 2026" ],
      [ "2026-10-01", "2026-10-05" ] => [ "October 1–5, 2026", "1–5 октября 2026" ],
      [ "2026-09-28", "2026-10-03" ] => [ "September 28 – October 3, 2026", "28 сентября – 3 октября 2026" ],
      [ "2026-12-30", "2027-01-02" ] => [ "December 30, 2026 – January 2, 2027", "30 декабря 2026 – 2 января 2027" ]
    }
    cases.each do |(starts_on, ends_on), (english, russian)|
      visit = Visit.new(starts_on: starts_on, ends_on: ends_on)
      assert_equal english, I18n.with_locale(:en) { visit.date_range_label }
      assert_equal russian, I18n.with_locale(:ru) { visit.date_range_label }
    end
  end
end
