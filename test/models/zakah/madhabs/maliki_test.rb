require "test_helper"

class Zakah::Madhabs::MalikiTest < ActiveSupport::TestCase
  ISLAMONLINE_HAWL = "https://fiqh.islamonline.net/%D8%A7%D9%84%D9%86%D8%B5%D8%A7%D8%A8-%D8%A3%D8%AB%D9%86%D8%A7%D8%A1-%D8%A7%D9%84%D8%AD%D9%88%D9%84/"

  setup do
    @maliki = Zakah::Madhabs::Maliki.new
  end

  test "values" do
    assert_equal BigDecimal("0.025"), @maliki.rate.value
    assert_equal({ gold_grams: 85, silver_grams: 595, basis: :lower }, @maliki.nisab.value)
    assert_equal %i[cash gold silver trade_goods], @maliki.combine_for_nisab.value
    assert_equal({ method: :surplus_first, deferred: :deducted, interest_owed: :not_deducted }, @maliki.debts.value)
    assert_equal({ calendar: :umm_al_qura, break_below_nisab: :any_day, gains: :join_hawl,
                   missing_day: :last_day_of_month, anniversary_check: :on_anniversary }, @maliki.hawl.value)
    assert_equal :give_away, @maliki.earned_interest.value
    assert_equal(
      { depository: :full_balance, savings_gold: :pure_gold_weight, trading: :market_value,
        long_term_fixed: :cash_only, mutual_fund: :market_value, for_resale: :market_value,
        not_for_resale: :exempt, vehicle: :exempt, worn_jewelry: :exempt,
        pension: :review, crypto: :review },
      @maliki.assets.transform_values(&:value)
    )
  end

  test "every ruling cites its exact sources" do
    expected = {
      "rate" => [ "https://www.islamweb.net/en/fatwa/470932/" ],
      "nisab" => [ "https://www.islamweb.net/en/fatwa/470932/" ],
      "combine_for_nisab" => [
        "https://www.islamweb.net/en/fatwa/401332/", "https://www.islamweb.net/en/fatwa/81848/",
        "https://www.islamweb.net/ar/fatwa/331138/", "https://www.islamweb.net/ar/fatwa/484021/",
        "https://www.islamweb.net/ar/fatwa/140040/"
      ],
      "assets.depository" => [ "https://www.islamweb.net/en/fatwa/401332/", "https://www.islamweb.net/en/fatwa/89755/" ],
      "assets.savings_gold" => [ "https://www.islamweb.net/en/fatwa/401332/" ],
      "assets.trading" => [ "https://www.islamweb.net/en/fatwa/20049/", "https://www.islamweb.net/en/fatwa/84386/" ],
      "assets.long_term_fixed" => [ "https://www.islamweb.net/en/fatwa/142781/" ],
      "assets.mutual_fund" => [ "https://www.islamweb.net/en/fatwa/101614/" ],
      "assets.for_resale" => [ "https://www.islamweb.net/en/fatwa/344731/" ],
      "assets.not_for_resale" => [ "https://www.islamweb.net/en/fatwa/344731/" ],
      "assets.vehicle" => [ "https://www.islamweb.net/en/fatwa/87557/" ],
      "assets.worn_jewelry" => [ "https://www.islamweb.net/ar/fatwa/208903/", "https://www.islamweb.net/en/fatwa/516292/" ],
      "assets.pension" => [
        "https://www.islamweb.net/en/fatwa/381421/", "https://www.islamweb.net/en/fatwa/83679/",
        "https://www.islamweb.net/en/fatwa/338818/", "https://www.islamweb.net/en/fatwa/88934/"
      ],
      "assets.crypto" => [ "https://www.islamweb.net/en/fatwa/525448/", "https://www.islamweb.net/ar/fatwa/441481/" ],
      "earned_interest" => [ "https://www.islamweb.net/en/fatwa/89755/" ],
      "debts" => [
        "https://www.dar-alifta.org/ar/fatwa/details/15928",
        "https://www.islamweb.net/en/fatwa/298531/", "https://www.islamweb.net/en/fatwa/116828/",
        "https://www.islamweb.net/ar/fatwa/119873/", "https://www.islamweb.net/ar/fatwa/158371/",
        "https://www.islamweb.net/en/fatwa/350707/", "https://www.islamweb.net/en/fatwa/87557/",
        "https://www.islamweb.net/ar/fatwa/137557/"
      ],
      "hawl" => [
        "https://www.islamweb.net/en/fatwa/49483/", "https://www.islamweb.net/en/fatwa/151353/", ISLAMONLINE_HAWL,
        "https://www.islamweb.net/ar/fatwa/364963/", "https://www.islamweb.net/ar/fatwa/140040/",
        "https://www.islamweb.net/ar/fatwa/140241/", "https://www.islamweb.net/ar/fatwa/288091/"
      ]
    }

    rulings = {
      "rate" => @maliki.rate, "nisab" => @maliki.nisab, "combine_for_nisab" => @maliki.combine_for_nisab,
      "earned_interest" => @maliki.earned_interest, "debts" => @maliki.debts, "hawl" => @maliki.hawl
    }
    @maliki.assets.each { |key, ruling| rulings["assets.#{key}"] = ruling }

    assert_equal expected, rulings.transform_values { |ruling| ruling.sources.map(&:url) }
    rulings.each_value do |ruling|
      ruling.sources.each do |source|
        next unless source.url.start_with?("https://www.islamweb.net/")

        assert source.url.end_with?("/#{source.label.sub("/", "/fatwa/")}/"), "#{source.label} does not match #{source.url}"
      end
    end
  end
end
