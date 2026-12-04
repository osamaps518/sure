require "test_helper"

class ZakahAccountSettingAnswersTest < ActiveSupport::TestCase
  setup do
    @user = users(:family_admin)
    @accounts = @user.accessible_accounts.where(id: [ accounts(:depository).id, accounts(:investment).id ])
  end

  test "writes only the columns given, for the accounts given" do
    ZakahAccountSetting.save_answers!(
      user: @user, accounts: @accounts, columns: %i[included asset_kind],
      answers: {
        accounts(:investment).id => { included: "1", asset_kind: "trading", debt_offset: "surplus" },
        accounts(:loan).id => { included: "1" }
      }
    )

    row = ZakahAccountSetting.find_by!(user: @user, account: accounts(:investment))
    assert row.included
    assert_equal "trading", row.asset_kind
    assert_nil row.debt_offset
    assert_not ZakahAccountSetting.exists?(account: accounts(:loan))
  end

  test "updates an existing row and leaves its other columns alone" do
    row = ZakahAccountSetting.create!(user: @user, account: accounts(:investment), included: true,
                                      asset_kind: "trading", debt_offset: "surplus", interest_amount: 5)

    ZakahAccountSetting.save_answers!(user: @user, accounts: @accounts, columns: %i[included asset_kind],
                                      answers: { accounts(:investment).id.to_s => { "included" => "0", "asset_kind" => "" } })

    row.reload
    assert_not row.included
    assert_nil row.asset_kind, "a blank answer clears the column"
    assert_equal "surplus", row.debt_offset
    assert_equal 5, row.interest_amount
  end

  test "all or nothing" do
    assert_raises(ActiveRecord::RecordInvalid) do
      ZakahAccountSetting.save_answers!(
        user: @user, accounts: @accounts, columns: %i[included asset_kind],
        answers: {
          accounts(:investment).id => { included: "1", asset_kind: "trading" },
          accounts(:depository).id => { included: "1", asset_kind: "trading" } # wrong type
        }
      )
    end

    assert_not ZakahAccountSetting.exists?(user: @user)
  end
end
