require "test_helper"

class Zakah::GapsViewTest < ActionView::TestCase
  helper ZakahHelper, ChatsHelper

  test "a gap's fix is an underlined text link under its message, not a button" do
    account = accounts(:investment)
    gap = Zakah::Gap.new(reason: :missing_asset_kind, subject: account)

    render partial: "zakah/gaps", locals: { gaps: [ gap ], blocking: [ gap ] }

    assert_select "[data-zakah-gaps] li p", text: I18n.t("zakah.gaps.missing_asset_kind", account: account.name)
    assert_select "[data-zakah-gaps] li p + a.text-link.underline[href=?][data-turbo-frame=modal]", edit_zakah_accounts_path,
                  text: I18n.t("zakah.gap_actions.choose_kind")
    assert_select "[data-zakah-gaps] a.bg-inverse", count: 0
  end

  test "only a gap that blocks the result offers a question with its message" do
    user = users(:family_admin)
    Current.stubs(:user).returns(user)
    user.stubs(:ai_enabled?).returns(true)
    gap = Zakah::Gap.new(reason: :missing_metal_quote, subject: :silver)
    warning = Zakah::Gap.new(reason: :no_balance_history, subject: accounts(:vehicle))

    render partial: "zakah/gaps", locals: { gaps: [ gap, warning ], blocking: [ gap ] }

    message = I18n.t("zakah.gaps.missing_metal_quote", metal: I18n.t("zakah.metals.silver"))
    assert_select "[data-zakah-gaps] li form[action=?]", chats_path, count: 1
    assert_select "li input[name='chat[content]'][value=?]", I18n.t("zakah.ask.gap", message: message)
  end
end
