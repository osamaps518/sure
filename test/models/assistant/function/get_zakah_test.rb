require "test_helper"
require_relative "../../../support/zakah_walk_test_helper"

class Assistant::Function::GetZakahTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper
  include ZakahWalkTestHelper

  setup do
    @user = users(:family_admin)
    @user.update!(preferences: @user.preferences.to_h.merge("preview_features_enabled" => true, "zakah_enabled" => true))
    travel_to_family_day(@user, HAWL_TODAY)
    @function = Assistant::Function::GetZakah.new(@user)
  end

  test "reports the amount due, dates and nisab from the completed anniversary" do
    checking = seed_anniversary_example(@user)
    assert @user.create_zakah_setting!.confirm_hawl_start(HAWL_START_ON)

    result = @function.call

    assert_equal :due, result[:status]
    assert_equal "$500.00", result[:due]
    assert_equal "$20,000.00", result[:net_zakatable_wealth]
    assert_equal "$0.00", result[:deductible_debt]
    assert_equal "$595.00", result[:nisab_threshold]
    assert_equal :silver, result[:nisab_basis]
    assert_equal "$19,405.00", result[:net_minus_nisab]
    assert_equal "Maliki", result[:madhab]
    assert_equal "2026-06-16", result[:valued_on]
    assert_equal({ start_on: "2025-06-26", confirmed: true, anniversary_on: "2026-06-16",
                   anniversary_hijri: "1 Muharram 1448 AH" }, result[:hawl])
    assert_includes result[:accounts], { name: checking.name, ruling: :depository, treatment: "Counted in full" }
    assert_empty result[:gaps]
    source = result[:sources].find { |item| item[:topics].include?(:rate) }
    assert_equal "en/470932", source[:title]
    assert_equal "https://www.islamweb.net/en/fatwa/470932/", source[:url]
  end

  test "explains an unsettled pension ruling and missing quotes without importing prices" do
    pension = accounts(:investment)
    pension.accountable.update!(subtype: "401k")
    ZakahAccountSetting.create!(user: @user, account: pension, included: true)

    ExchangeRate.expects(:find_or_fetch_rate).never
    result = nil
    assert_no_enqueued_jobs do
      result = @function.call("account_name" => pension.name)
    end

    assert_equal :incomplete, result[:status]
    assert_nil result[:due]
    assert_nil result[:net_minus_nisab]
    assert_nil result[:nisab_threshold]
    assert_not result[:hawl][:confirmed]
    line = result[:accounts].sole
    assert_equal :pension, line[:ruling]
    assert_equal "Needs review", line[:treatment]
    reason = I18n.t("zakah.gaps.needs_review", account: pension.name)
    assert_includes line[:gaps], reason
    assert_includes result[:gaps], reason
    assert_includes result[:gaps], "Silver price unavailable for this date."
    assert result[:sources].any? { |source| source[:topics].include?(:pension) && source[:title] == "en/381421" }
  end

  test "uses only the caller's selections and visible accounts for exclusions" do
    member = users(:family_member)
    member.update!(preferences: @user.preferences)
    checking = seed_anniversary_example(@user)
    private_account = accounts(:investment)
    function = Assistant::Function::GetZakah.new(member)

    result = function.call
    assert_equal :incomplete, result[:status]
    assert_includes result[:gaps], I18n.t("zakah.gaps.no_accounts_chosen")
    assert_includes result[:accounts], { name: checking.name, treatment: I18n.t("zakah.accounts.table.not_selected") }
    assert_empty function.call("account_name" => private_account.name)[:accounts]
  end

  test "distinguishes a shortfall from a pending hawl without projecting an amount due" do
    seed_checking_balances(@user, HAWL_TODAY - 1 => 594, HAWL_TODAY => 600)
    seed_metal_quotes(HAWL_TODAY - 1, HAWL_TODAY)
    travel_to_family_day(@user, HAWL_TODAY - 1)

    below = @function.call
    assert_equal :below_nisab, below[:status]
    assert_equal "-$1.00", below[:net_minus_nisab]
    assert_nil below[:due]

    travel_to_family_day(@user, HAWL_TODAY)
    assert @user.create_zakah_setting!.confirm_hawl_start(HAWL_TODAY)
    pending = @function.call
    assert_equal :hawl_pending, pending[:status]
    assert_equal HAWL_TODAY.iso8601, pending[:valued_on]
    assert pending[:hawl][:confirmed]
    assert_nil pending[:due]
  end

  test "rejects direct calls when either feature toggle is off" do
    Zakah::Report.expects(:new).never
    @user.update!(preferences: @user.preferences.merge("zakah_enabled" => false))
    assert_equal({ error: I18n.t("zakah.not_enabled") }, @function.call)

    @user.update!(preferences: @user.preferences.merge("preview_features_enabled" => false, "zakah_enabled" => true))
    assert_equal({ error: I18n.t("preview.not_enabled") }, @function.call)
  end
end
