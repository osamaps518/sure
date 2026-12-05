require "test_helper"

class Zakah::SummaryViewTest < ActionView::TestCase
  helper ZakahHelper

  setup do
    @anniversary = Date.new(2026, 6, 16)
    @start = Date.new(2025, 6, 26)
    @today = @anniversary + 1
  end

  test "due shows the amount with its rate, one completed-and-valued line, and a completed ring" do
    render_summary(status: :due, due: usd(250), confirmed_start_on: @start, anniversary_on: @anniversary, complete: true)

    assert_select "[data-zakah-summary=due] [data-zakah-headline] .privacy-sensitive", text: "$250.00"
    assert_select "[data-zakah-headline] + [data-zakah-rate]", text: I18n.t("zakah.result.rate_of_net", rate: "2.5%")
    assert_select "[data-zakah-valued-on]", text: I18n.t("zakah.summary.completed_and_valued_on", date: I18n.l(@anniversary)), count: 1
    assert_select "p", text: I18n.t("zakah.summary.first_year_only"), count: 0
    assert_select "p", text: valued_on(@anniversary), count: 0
    assert_select "p", text: I18n.t("zakah.hawl.completed_on", date: I18n.l(@anniversary)), count: 0
    assert_select "[data-zakah-summary-net].privacy-sensitive", text: "$10,000.00"
    assert_select "[data-zakah-summary-nisab].privacy-sensitive", text: "$595.00"
    assert_select "p", text: /\(silver\)/
    assert_select "[role=progressbar][aria-valuenow='100'][aria-label=?]", I18n.t("zakah.summary.hawl_complete")
    assert_select "p", text: "Hawl complete"
    assert_select "[role=img][aria-label=?]", I18n.t("zakah.summary.wealth_at_nisab")
    assert_select "a[href^='#zakah-step-']", count: 0
  end

  test "a saved year keeps the due layout with its payment tag while the ring follows the next hawl" do
    @today = @anniversary + 10
    next_hawl = Zakah::Hawl::Status.new(found_start_on: nil, confirmed_start_on: @anniversary, anniversary_on: @anniversary + 354,
                                        complete: false, gaps: [])
    year = ZakahYear.new(anniversary_on: @anniversary, due_amount: 250, currency: "USD", paid_at: Time.current)
    render_summary(status: :due, due: usd(250), confirmed_start_on: @start, anniversary_on: @anniversary, complete: true,
                   progress_hawl: next_hawl, year: year)

    assert_select "[data-zakah-summary=due]" do
      assert_select "span", text: I18n.t("zakah.history.status.paid")
      assert_select "span", text: I18n.t("zakah.summary.status.due"), count: 0
      assert_select "[data-zakah-headline] .privacy-sensitive", text: "$250.00"
      assert_select "[data-zakah-valued-on]", text: I18n.t("zakah.summary.completed_and_valued_on", date: I18n.l(@anniversary))
      assert_select "[role=progressbar][aria-valuenow='2'][aria-label='10 of 354 days elapsed']"
    end
  end

  test "pending uses today's valuation and the confirmed year's actual duration" do
    @today = @anniversary - 1
    render_summary(status: :hawl_pending, confirmed_start_on: @start, anniversary_on: @anniversary)

    assert_select "[data-zakah-summary=hawl_pending] [data-zakah-headline]", text: I18n.l(@anniversary)
    assert_select "[data-zakah-valued-on]", text: valued_on(@today), count: 1
    assert_select "[data-zakah-rate]", count: 0
    assert_select "p", text: I18n.t("zakah.summary.first_year_only"), count: 0
    assert_select "[role=progressbar][aria-valuenow='99'][aria-label='354 of 355 days elapsed']"
  end

  test "below on an anniversary shows the valuation date and preserves a known zero" do
    @today = @anniversary
    render_summary(status: :below_nisab, total: usd(0), confirmed_start_on: @start, anniversary_on: @anniversary, complete: true)

    assert_select "[data-zakah-headline]", text: I18n.t("zakah.summary.no_zakah_due")
    assert_select "[data-zakah-valued-on]", text: valued_on(@anniversary)
    assert_select "p", text: I18n.t("zakah.summary.first_year_only"), count: 0
    assert_select "p", text: I18n.t("zakah.result.below_nisab", date: I18n.l(@anniversary))
    assert_select "[data-zakah-summary-net]", text: "$0.00"
    assert_select "[role=img][aria-label=?]", I18n.t("zakah.summary.wealth_below_nisab")
  end

  test "below today describes the reset and omits the valuation date and ring" do
    drop = Zakah::Hawl::Drop.new(start_on: @start, on: @today, net: usd(200), nisab: usd(595))
    render_summary(status: :below_nisab, total: drop.net, below_nisab_today: true, reset: drop)

    assert_select "[data-zakah-headline]", text: I18n.t("zakah.summary.no_zakah_due")
    assert_select "p", text: I18n.t("zakah.summary.hawl_reset", date: I18n.l(drop.on))
    assert_select "p", text: I18n.t("zakah.result.below_today")
    assert_select "[data-zakah-valued-on], [role=progressbar]", count: 0
  end

  test "an unconfirmed restart shows today's balances, proposed anniversary and confirm link" do
    found = @today - 3
    proposed = @today + 351
    drop = Zakah::Hawl::Drop.new(start_on: @start, on: found - 1, net: usd(200), nisab: usd(595))
    gap = Zakah::Gap.new(reason: :hawl_start_unconfirmed, on: found)
    render_summary(status: :incomplete, owned: { hawl: [ gap ] }, found_start_on: found, anniversary_on: proposed, reset: drop)

    assert_select "[data-zakah-headline]", text: I18n.t("zakah.summary.unknown")
    assert_select "[data-zakah-valued-on]", text: valued_on(@today)
    assert_select "p", text: I18n.t("zakah.summary.first_year_only"), count: 0
    assert_select "p", text: I18n.t("zakah.summary.hawl_reset", date: I18n.l(drop.on))
    assert_select "p", text: I18n.t("zakah.summary.hawl_found", date: I18n.l(found))
    assert_select "p", text: I18n.t("zakah.hawl.proposed_anniversary", date: I18n.l(proposed))
    assert_select "a[href='#zakah-hawl-confirm']", text: I18n.t("zakah.summary.review_hawl_date")
    assert_select "a[href='#zakah-step-hawl']", text: I18n.t("zakah.summary.review_items", count: 1)
    assert_select "[role=progressbar]", count: 0
  end

  test "a lower bound on a restart offers manual entry and shows the known supporting amount" do
    drop = Zakah::Hawl::Drop.new(start_on: @start, on: @today - 10, net: usd(200), nisab: usd(595))
    since = @today - 3
    gap = Zakah::Gap.new(reason: :hawl_day_unknown, on: since - 1)
    render_summary(status: :incomplete, threshold: nil, owned: { hawl: [ gap ] }, since_at_least_on: since, reset: drop)

    assert_select "p", text: I18n.t("zakah.summary.hawl_reset", date: I18n.l(drop.on))
    assert_select "p", text: I18n.t("zakah.hawl.since_at_least", date: I18n.l(since))
    assert_select "a[href=?][data-turbo-frame=modal]", edit_zakah_hawl_path
    assert_select "[data-zakah-summary-net]", text: "$10,000.00"
    assert_select "[data-zakah-summary-nisab]", text: I18n.t("zakah.unknown_amount")
    assert_select "[role=img], [role=progressbar]", count: 0
  end

  test "an unknown start offers manual entry without displaying an invented date" do
    gap = Zakah::Gap.new(reason: :hawl_day_unknown, on: @today)
    render_summary(status: :incomplete, total: nil, owned: { hawl: [ gap ] })

    assert_select "[data-zakah-summary-net]", text: I18n.t("zakah.unknown_amount")
    assert_select "[data-zakah-summary-nisab]", text: "$595.00"
    assert_select "a[href=?][data-turbo-frame=modal]", edit_zakah_hawl_path
    assert_select "p", text: /Found hawl start|Above nisab since at least/, count: 0
  end

  test "an incomplete valuation can still show a confirmed hawl's progress" do
    render_summary(status: :incomplete, total: nil, threshold: nil, confirmed_start_on: @start, anniversary_on: @anniversary, complete: true)

    assert_select "[data-zakah-summary=incomplete] [role=progressbar][aria-valuenow='100']"
    assert_select "[role=img]", count: 0
  end

  test "a result whose next anniversary has passed says it covers only the first year" do
    @today = Date.new(2027, 6, 6)
    render_summary(status: :due, due: usd(250), confirmed_start_on: @start, anniversary_on: @anniversary, complete: true,
                   next_anniversary_reached: true)

    assert_select "[data-zakah-valued-on] + p", text: I18n.t("zakah.summary.first_year_only"), count: 1
  end

  test "preparing quotes alone show the preparing pill without a count or review link" do
    render_summary(status: :incomplete, threshold: nil, preparing_prices: true)

    assert_select "span", text: I18n.t("zakah.nisab.preparing.title")
    assert_select "span", text: I18n.t("zakah.summary.status.incomplete"), count: 0
    assert_select "a[href^='#zakah-step-']", count: 0
  end

  test "incomplete counts visible items once and links to the first owner in step order" do
    accounts_needing_kinds = [ accounts(:investment), accounts(:property) ].map do |account|
      Zakah::Gap.new(reason: :missing_asset_kind, subject: account)
    end
    owned = { hawl: [ Zakah::Gap.new(reason: :hawl_day_unknown, on: @today) ], assets: accounts_needing_kinds }
    render_summary(status: :incomplete, total: nil, owned: owned)

    assert_select "span", text: "Estimate incomplete", count: 1
    assert_select "a[href='#zakah-step-assets']", text: "Review 3 items", count: 1
    assert_select "li", count: 0
  end

  test "a history warning can accompany a due result" do
    owned = { assets: [ Zakah::Gap.new(reason: :before_history, subject: accounts(:depository), on: @start) ] }
    render_summary(status: :due, due: usd(250), owned: owned, confirmed_start_on: @start, anniversary_on: @anniversary, complete: true)

    assert_select "[data-zakah-summary=due] [data-zakah-headline]", text: "$250.00"
    assert_select "span", text: I18n.t("zakah.summary.status.due"), count: 1
    assert_select "a[href='#zakah-step-assets']", text: "Review 1 item"
  end

  test "due shows the food estimate in the family callout, with its source in a tooltip" do
    render_summary(status: :due, due: Money.new(1_000, "AUD"), confirmed_start_on: @start, anniversary_on: @anniversary, complete: true)

    assert_select "[data-zakah-family-food]" do
      assert_select "[data-zakah-family-food-text]", text: "Your zakah could feed 10 families for a month." do
        assert_select ".privacy-sensitive", text: "10 families"
      end
      assert_select "[role=tooltip]", text: /Islamic Relief Australia's A\$99 food pack/
      assert_select "a", count: 0
    end
  end

  test "the families estimate is hidden unless zakah is due" do
    render_summary(status: :hawl_pending, confirmed_start_on: @start, anniversary_on: @anniversary)

    assert_select "[data-zakah-family-food]", count: 0
  end

  test "the explanation chains a due amount from the total, debts and surplus to the rate" do
    render_summary(status: :due, total: usd(20_000), debt: usd(15_000), surplus: usd(10_000), due: usd(375),
                   confirmed_start_on: @start, anniversary_on: @anniversary, complete: true)

    title = I18n.t("zakah.summary_explanation.title.due")
    assert_select "[data-zakah-summary=due] button[aria-label=?][aria-haspopup=dialog]", title
    assert_select "[data-zakah-explanation=due]" do
      assert_select "h2", text: title
      assert_explanation_row :total, "$20,000.00"
      assert_explanation_row :eligible_debt, "$15,000.00"
      assert_explanation_row :surplus_applied, "$10,000.00"
      assert_explanation_row :deducted, "−$5,000.00"
      assert_explanation_row :net, "$15,000.00"
      assert_explanation_row :nisab, "$595.00", label: "Nisab (silver)"
      assert_select "p", text: I18n.t("zakah.summary_explanation.reached", date: I18n.l(@anniversary))
      assert_explanation_row :due, "$15,000.00 × 2.5% = $375.00"
    end
  end

  test "the explanation of a below-nisab result says nothing is due, with no rate" do
    @today = @anniversary
    render_summary(status: :below_nisab, total: usd(500), confirmed_start_on: @start, anniversary_on: @anniversary, complete: true)

    assert_select "button[aria-label=?]", I18n.t("zakah.summary_explanation.title.below_nisab")
    assert_select "[data-zakah-explanation=below_nisab]" do
      assert_explanation_row :total, "$500.00"
      assert_explanation_row :deducted, "−$0.00"
      assert_explanation_row :net, "$500.00"
      assert_explanation_row :nisab, "$595.00"
      assert_select "p", text: I18n.t("zakah.summary_explanation.below", date: I18n.l(@anniversary))
      assert_select "[data-zakah-explanation-row=eligible_debt], [data-zakah-explanation-row=due]", count: 0
    end
  end

  test "below today explains today's figures" do
    drop = Zakah::Hawl::Drop.new(start_on: @start, on: @today, net: usd(200), nisab: usd(595))
    render_summary(status: :below_nisab, total: drop.net, below_nisab_today: true, reset: drop)

    assert_select "[data-zakah-explanation=below_nisab] p", text: I18n.t("zakah.summary_explanation.below", date: I18n.l(@today))
  end

  test "pending and incomplete results have no explanation" do
    @today = @anniversary - 1
    render_summary(status: :hawl_pending, confirmed_start_on: @start, anniversary_on: @anniversary)
    assert_select "[data-zakah-explanation], button[aria-haspopup=dialog]", count: 0

    render_summary(status: :incomplete, total: nil, owned: { hawl: [ Zakah::Gap.new(reason: :hawl_day_unknown, on: @today) ] })
    assert_select "[data-zakah-explanation], button[aria-haspopup=dialog]", count: 0
  end

  private
    def assert_explanation_row(key, value, label: nil)
      assert_select "[data-zakah-explanation-row=#{key}]" do
        assert_select "dt", text: label if label
        assert_select "dd.privacy-sensitive", text: value
      end
    end

    def render_summary(status:, total: usd(10_000), debt: nil, surplus: usd(0), threshold: usd(595), due: nil, owned: {},
                       preparing_prices: false, progress_hawl: nil, year: nil, **hawl_attributes)
      hawl = Zakah::Hawl::Status.new(**{ found_start_on: nil, confirmed_start_on: nil, anniversary_on: nil,
                                       complete: false, gaps: [] }.merge(hawl_attributes))
      nisab = Zakah::Nisab::Value.new(threshold: threshold, basis: threshold && :silver, gold: nil, silver: threshold,
                                      gold_quote_on: nil, silver_quote_on: nil, gaps: [])
      result = Zakah::Calculator::Result.new(status: status, due: due, anniversary_on: hawl.anniversary_on, gaps: [])
      gap_groups = ZakahHelper::STEP_ORDER.index_with { |step| { owned: owned.fetch(step, []), inherited: [] } }
      debt_lines = debt ? [ Zakah::NetWealth::Line.new(account: accounts(:credit_card), value: debt, ruling_key: nil, gaps: [],
                                                       treatment: :debt, debt_offset: nil, history_starts_on: nil) ] : []
      breakdown = Zakah::NetWealth::Breakdown.new(lines: debt_lines, zakatable_total: total, eligible_debt: debt || usd(0),
                                                  surplus_assets: surplus, earned_interest: usd(0), interest_owed: usd(0), gaps: [])
      rules = Zakah::Madhabs::Maliki.new
      net_figures = Zakah::Calculator.net(breakdown, rules: rules)

      render partial: "zakah/summary", locals: { result: result, rules: rules, breakdown: breakdown, net_figures: net_figures,
                                                net: net_figures.net.amount,
                                                nisab: nisab, hawl: hawl, today: @today, gap_groups: gap_groups,
                                                preparing_prices: preparing_prices, progress_hawl: progress_hawl || hawl, year: year }
    end

    def valued_on(date) = I18n.t("zakah.result.valued_on", date: I18n.l(date))

    def usd(amount) = Money.new(amount, "USD")
end
