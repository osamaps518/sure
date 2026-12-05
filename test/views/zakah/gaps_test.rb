require "test_helper"

class Zakah::GapsViewTest < ActionView::TestCase
  helper ZakahHelper

  test "a gap's fix is an underlined text link under its message, not a button" do
    account = accounts(:investment)
    gap = Zakah::Gap.new(reason: :missing_asset_kind, subject: account)

    render partial: "zakah/gaps", locals: { gaps: [ gap ] }

    assert_select "[data-zakah-gaps] li p", text: I18n.t("zakah.gaps.missing_asset_kind", account: account.name)
    assert_select "[data-zakah-gaps] li p + a.text-link.underline[href=?][data-turbo-frame=modal]", edit_zakah_accounts_path,
                  text: I18n.t("zakah.gap_actions.choose_kind")
    assert_select "[data-zakah-gaps] a.bg-inverse", count: 0
  end
end
