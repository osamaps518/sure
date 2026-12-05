# The rulings the madhabs in the app share. It is not a madhab: each school
# subclasses it and gives the three rules they differ on (worn_jewelry,
# debt_method and hawl_break). The shared rulings cite Islamweb fatwas.
class Zakah::Madhabs::Base
  # The Zakah::Madhab key, or "custom" for the user's own rules.
  def key = Zakah::Madhab::REGISTRY.key(self.class.name)

  def custom? = false

  # 2.5% of the whole net amount, not just the part above nisab.
  def rate = ruling(BigDecimal("0.025"), "en/470932")

  def nisab = ruling({ gold_grams: 85, silver_grams: 595, basis: :lower }, "en/470932")

  def combine_for_nisab
    ruling(%i[cash gold silver trade_goods], "en/401332", "en/81848", "ar/331138", "ar/484021", "ar/140040")
  end

  # Keyed by a line's ruling_key. The value says how the asset counts, so the
  # code valuing it reads the ruling instead of hard-coding it.
  def assets
    {
      depository: ruling(:full_balance, "en/401332", "en/89755"),
      savings_gold: ruling(:pure_gold_weight, "en/401332"),
      trading: ruling(:market_value, "en/20049", "en/84386"),
      long_term_fixed: ruling(:cash_only, "en/142781"),
      mutual_fund: ruling(:market_value, "en/101614"),
      for_resale: ruling(:market_value, "en/344731"),
      not_for_resale: ruling(:exempt, "en/344731"),
      vehicle: ruling(:exempt, "en/87557"),
      worn_jewelry: worn_jewelry,
      pension: ruling(:review, "en/381421", "en/83679", "en/338818", "en/88934"),
      crypto: ruling(:review, "en/525448", "ar/441481")
    }
  end

  # Not zakah: all of it is given away. The page says so; there is no amount to enter.
  def earned_interest = ruling(:give_away, "en/89755")

  # Due and deferred debts alike; interest owed isn't deducted. The method
  # (debt_method) says how much of the debt is deducted.
  def debts
    with_sources({ method: debt_method.value, deferred: :deducted, interest_owed: :not_deducted },
                 debt_method.sources, "ar/119873", "ar/158371", "en/350707", "en/87557", "ar/137557")
  end

  # A Hijri year in the Umm al-Qura calendar. Gains join the running hawl.
  # The user can choose the start date; hawl_break says which valued days
  # below nisab after it reset the hawl. Zakah is checked on the anniversary
  # itself: once due it is a debt (ar/140241, ar/288091).
  #
  # missing_day is an app convention, not a fiqh ruling, so it cites no fatwa:
  # when the anniversary month has no day 30, the hawl ends on its last day.
  # This can bring the anniversary forward by at most one day.
  def hawl
    with_sources({ calendar: :umm_al_qura, break_below_nisab: hawl_break.value, gains: :join_hawl,
                   missing_day: :last_day_of_month, anniversary_check: :on_anniversary },
                 [ source("en/49483") ], hawl_break.sources, "ar/364963", "ar/140040", "ar/140241", "ar/288091")
  end

  # Zakat al-Fitr: whether its cash value may be paid instead of the food.
  # Hanafi says yes; the other schools give the food itself.
  def fitr_payment
    raise NotImplementedError
  end

  # The three rules the madhabs in the app differ on. Each school gives all
  # three, citing only that rule's sources.
  def worn_jewelry
    raise NotImplementedError
  end

  def debt_method
    raise NotImplementedError
  end

  def hawl_break
    raise NotImplementedError
  end

  private
    # Each source is an Islamweb label such as "en/470932", or a Zakah::Source.
    def ruling(value, *sources)
      Zakah::Ruling.new(value: value, sources: sources.map { |item| item.is_a?(Zakah::Source) ? item : source(item) })
    end

    def with_sources(value, *groups)
      ruling(value, *groups.flatten.uniq)
    end

    # An Islamweb label, or any other source given by its label and full URL.
    def source(label, url = nil)
      return Zakah::Source.new(label: label, url: url) if url

      language, id = label.split("/")
      Zakah::Source.new(label: label, url: "https://www.islamweb.net/#{language}/fatwa/#{id}/")
    end

    # Islamweb has no single fatwa listing the four schools on debts or on a
    # dip below nisab during the hawl, so the school profiles cite these.
    def dar_al_ifta_debts = source("Dar al-Ifta 15928", "https://www.dar-alifta.org/ar/fatwa/details/15928")

    def islamonline_hawl
      source("IslamOnline", "https://fiqh.islamonline.net/%D8%A7%D9%84%D9%86%D8%B5%D8%A7%D8%A8-%D8%A3%D8%AB%D9%86%D8%A7%D8%A1-%D8%A7%D9%84%D8%AD%D9%88%D9%84/")
    end

    def islamic_portal_hawl
      source("IslamicPortal 175831", "https://islamqa.org/hanafi/islamicportal/175831/wealth-decreases-to-less-than-nisab-during-the-year/")
    end

    # The Maliki, Shafi'i and Hanbali view on the two rules where Hanafi differs.
    def majority_worn_jewelry = ruling(:exempt, "ar/208903", "en/516292")

    # A valued day below nisab after the start and through its first anniversary resets the hawl.
    def majority_hawl_break = ruling(:any_day, "en/151353", islamonline_hawl)

    def majority_fitr_payment = ruling(:food_only, "ar/71201", "ar/40882")
end
