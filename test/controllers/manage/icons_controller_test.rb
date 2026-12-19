require "test_helper"

class Manage::IconsControllerTest < ActionDispatch::IntegrationTest
  setup do
    @pokrov = icons(:pokrov)
    @iveron = icons(:iveron)
  end

  test "requires sign-in" do
    get manage_icons_path
    assert_redirected_to new_session_path

    patch manage_icon_path(@pokrov), params: { icon: { name: "Changed" } }
    assert_redirected_to new_session_path
    assert_equal "Pokrov Icon of the Theotokos", @pokrov.reload.name
  end

  # --- priests: 404 everywhere ---

  test "priest gets 404 on every icon action" do
    sign_in_as users(:priest)

    get manage_icons_path
    assert_response :not_found
    get new_manage_icon_path
    assert_response :not_found
    post manage_icons_path, params: { icon: { name: "New", slug: "new" } }
    assert_response :not_found
    get edit_manage_icon_path(@pokrov)
    assert_response :not_found
    patch manage_icon_path(@pokrov), params: { icon: { name: "Changed" } }
    assert_response :not_found
    delete manage_icon_path(@iveron)
    assert_response :not_found

    assert_equal "Pokrov Icon of the Theotokos", @pokrov.reload.name
    assert Icon.exists?(@iveron.id)
    assert_not Icon.exists?(slug: "new")
  end

  # --- guardians: edit stewarded icons only ---

  test "guardian index lists only stewarded icons" do
    sign_in_as users(:guardian)
    get manage_icons_path

    assert_response :success
    assert_select "td", text: @pokrov.name
    assert_select "td", text: @iveron.name, count: 0
    assert_select "a", text: "New icon", count: 0
    assert_select "button", text: "Delete", count: 0
  end

  test "guardian edits a stewarded icon" do
    sign_in_as users(:guardian)

    get edit_manage_icon_path(@pokrov)
    assert_response :success
    assert_select "input[type=file][accept=?]", "image/jpeg,image/png,image/webp"

    patch manage_icon_path(@pokrov), params: { icon: { summary: "New summary", published: "0" } }
    assert_redirected_to edit_manage_icon_path(@pokrov)
    @pokrov.reload
    assert_equal "New summary", @pokrov.summary
    assert_not @pokrov.published?
  end

  test "guardian cannot edit an icon they do not steward" do
    sign_in_as users(:guardian)

    get edit_manage_icon_path(@iveron)
    assert_response :not_found
    patch manage_icon_path(@iveron), params: { icon: { name: "Hijacked" } }
    assert_response :not_found
    assert_equal "Iveron Icon of the Theotokos", @iveron.reload.name
  end

  # --- Russian text ---

  RUSSIAN = { name_ru: "Покровская икона Божией Матери", summary_ru: "Краткое описание.",
              history_ru: "История иконы.", feast_days_ru: "1 октября" }.freeze

  test "the form has fields for the Russian text" do
    sign_in_as users(:guardian)
    get edit_manage_icon_path(@pokrov)

    assert_select "fieldset#icon_russian" do
      assert_select "legend", text: "Russian (optional)"
      assert_select "#icon_russian_hint", text: /Where a field is blank, they see the English text/
      assert_select "input[name='icon[name_ru]'][lang=ru]"
      assert_select "textarea[name='icon[summary_ru]'][lang=ru]"
      assert_select "textarea[name='icon[history_ru]'][lang=ru]"
      assert_select "input[name='icon[feast_days_ru]'][lang=ru]"
      assert_select "label[for=icon_name_ru]", text: "Name in Russian"
    end
  end

  test "guardian can save the Russian text of a stewarded icon" do
    sign_in_as users(:guardian)

    patch manage_icon_path(@pokrov), params: { icon: RUSSIAN }
    assert_redirected_to edit_manage_icon_path(@pokrov)
    assert_equal "Icon updated.", flash[:notice]
    @pokrov.reload
    RUSSIAN.each { |attribute, value| assert_equal value, @pokrov[attribute], attribute }
    assert_equal "Pokrov Icon of the Theotokos", @pokrov.name, "the English name is untouched"
  end

  test "admin can create an icon with Russian text" do
    sign_in_as users(:admin)

    post manage_icons_path, params: { icon: { name: "Kursk Root Icon", slug: "kursk-root", **RUSSIAN } }
    icon = Icon.find_by!(slug: "kursk-root")
    assert_redirected_to edit_manage_icon_path(icon)
    assert_equal RUSSIAN[:name_ru], icon.name_ru
    assert_equal RUSSIAN[:history_ru], icon.history_ru
  end

  test "guardian cannot write the Russian text of an icon they do not steward" do
    sign_in_as users(:guardian)

    patch manage_icon_path(@iveron), params: { icon: RUSSIAN }
    assert_response :not_found
    @iveron.reload
    RUSSIAN.each_key { |attribute| assert_nil @iveron[attribute], attribute }
  end

  test "priest cannot write the Russian text of any icon" do
    sign_in_as users(:priest)

    patch manage_icon_path(@pokrov), params: { icon: RUSSIAN }
    assert_response :not_found
    assert_nil @pokrov.reload.name_ru
  end

  test "guardian cannot create or delete icons" do
    sign_in_as users(:guardian)

    get new_manage_icon_path
    assert_response :not_found
    assert_no_difference -> { Icon.count } do
      post manage_icons_path, params: { icon: { name: "New", slug: "new" } }
    end
    assert_response :not_found
    assert_no_difference -> { Icon.count } do
      delete manage_icon_path(@pokrov)
    end
    assert_response :not_found
  end

  # --- admins: everything ---

  test "admin lists, creates, edits and deletes icons" do
    sign_in_as users(:admin)

    get manage_icons_path
    assert_response :success
    assert_select "td", text: @iveron.name

    get new_manage_icon_path
    assert_response :success

    assert_difference -> { Icon.count } do
      post manage_icons_path, params: { icon: { name: "Kursk Root Icon", slug: "kursk-root", published: "1" } }
    end
    icon = Icon.find_by!(slug: "kursk-root")
    assert_redirected_to edit_manage_icon_path(icon)
    assert icon.published?

    get edit_manage_icon_path(@iveron)
    assert_response :success
    patch manage_icon_path(@iveron), params: { icon: { feast_days: "October 13" } }
    assert_equal "October 13", @iveron.reload.feast_days

    assert_difference -> { Icon.count }, -1 do
      delete manage_icon_path(icon)
    end
    assert_redirected_to manage_icons_path
  end

  test "invalid icon re-renders the form with errors" do
    sign_in_as users(:admin)

    post manage_icons_path, params: { icon: { name: "", slug: "Bad Slug" } }
    assert_response :unprocessable_entity
    assert_select ".errors li", minimum: 2

    patch manage_icon_path(@pokrov), params: { icon: { slug: "Bad Slug" } }
    assert_response :unprocessable_entity
    assert_select ".errors"
    # The form still posts to the stored slug.
    assert_select "form[action=?]", manage_icon_path("pokrov")
    assert_equal "pokrov", @pokrov.reload.slug
  end

  test "deleting an icon with visits shows the restriction as an alert" do
    sign_in_as users(:admin)

    assert_no_difference -> { Icon.count } do
      delete manage_icon_path(@pokrov)
    end
    assert_redirected_to manage_icons_path
    assert_match(/Cannot delete record because dependent visits exist/, flash[:alert])
  end

  # --- images ---

  test "accepts a PNG image and can remove it" do
    sign_in_as users(:guardian)

    patch manage_icon_path(@pokrov), params: { icon: { image: fixture_file_upload("pixel.png", "image/png") } }
    assert_redirected_to edit_manage_icon_path(@pokrov)
    assert @pokrov.reload.image.attached?
    assert_equal "image/png", @pokrov.image.blob.content_type

    get edit_manage_icon_path(@pokrov)
    assert_select "img.manage-thumb"
    assert_select "input[type=checkbox][name=remove_image]"

    patch manage_icon_path(@pokrov), params: { icon: { summary: "Same" }, remove_image: "1" }
    assert_redirected_to edit_manage_icon_path(@pokrov)
    assert_not @pokrov.reload.image.attached?
  end

  test "rejects a GIF image" do
    sign_in_as users(:guardian)

    patch manage_icon_path(@pokrov), params: { icon: { image: fixture_file_upload("pixel.gif", "image/gif") } }
    assert_response :unprocessable_entity
    assert_select ".errors li", text: /must be a JPEG, PNG or WebP file/
    assert_not @pokrov.reload.image.attached?
  end

  test "rejects a GIF that claims to be a PNG" do
    sign_in_as users(:guardian)

    patch manage_icon_path(@pokrov), params: { icon: { image: fixture_file_upload("pixel.gif", "image/png") } }
    assert_response :unprocessable_entity
    assert_not @pokrov.reload.image.attached?
  end

  # --- version history ---

  test "edit page shows version history after an update" do
    sign_in_as users(:guardian)

    patch manage_icon_path(@pokrov), params: { icon: { feast_days: "October 1" } }
    get edit_manage_icon_path(@pokrov)

    assert_response :success
    assert_select ".versions tbody tr" do
      assert_select "td", text: "Reader Nectarios"
      assert_select "td", text: "Updated"
      assert_select "li", text: /Feast days.*\(blank\).*October 1/m
      assert_select "li span[title=feast_days]", text: "Feast days"
    end
    assert_select ".versions li", text: /Updated at/, count: 0
    assert_select ".versions li span[title=updated_at]", count: 0
  end
end
