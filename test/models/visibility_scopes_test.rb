require "test_helper"

class VisibilityScopesTest < ActiveSupport::TestCase
  test "icon management scope follows stewardship" do
    assert_equal Icon.all.to_a.sort_by(&:id), Icon.manageable_by(users(:admin)).to_a.sort_by(&:id)
    assert_equal [ icons(:pokrov) ], Icon.manageable_by(users(:guardian)).to_a
    assert_empty Icon.manageable_by(users(:priest))
  end

  test "visit management scope matches User#can_manage_visit?" do
    users(:admin, :guardian, :priest, :other_priest).each do |user|
      Visit.find_each do |visit|
        assert_equal user.can_manage_visit?(visit), Visit.manageable_by(user).include?(visit),
          "#{user.email_address} / visit #{visit.id}"
      end
    end
  end

  test "parishes are managed by admins and guardians only" do
    assert Parish.manageable_by(users(:admin)).exists?
    assert Parish.manageable_by(users(:guardian)).exists?
    assert_empty Parish.manageable_by(users(:priest))
  end

  test "priests moderate testimonies tied to their parishes' visits" do
    assert_equal [ testimonies(:pending) ], Testimony.moderatable_by(users(:priest)).to_a
    assert_equal [ testimonies(:approved) ], Testimony.moderatable_by(users(:other_priest)).to_a
    assert_equal 2, Testimony.moderatable_by(users(:guardian)).count
    assert_equal Testimony.count, Testimony.moderatable_by(users(:admin)).count
  end

  test "a testimony's visit must belong to the same icon" do
    other = Icon.create!(name: "Other", slug: "other")
    testimony = Testimony.new(icon: other, visit: visits(:upcoming), body: "x", consent_to_publish: true)
    assert_not testimony.valid?
    assert testimony.errors[:visit].any?
  end

  test "icon images must be small jpeg, png or webp files" do
    icon = icons(:pokrov)
    icon.image.attach(io: StringIO.new("GIF89a"), filename: "x.gif", content_type: "image/gif")
    assert_not icon.valid?
    assert icon.errors[:image].any?

    icon.image.attach(io: StringIO.new("x" * Icon::IMAGE_MAX_SIZE), filename: "big.png", content_type: "image/png")
    assert_not icon.valid?

    icon.image.attach(io: StringIO.new("\x89PNG\r\n"), filename: "ok.png", content_type: "image/png")
    assert icon.valid?, icon.errors.full_messages.to_sentence
  end

  test "public label shows only dates and location" do
    label = visits(:details_hidden).public_label
    assert_includes label, "Riverton, NY, US"
    assert_not_includes label, "Holy Trinity"
  end
end
