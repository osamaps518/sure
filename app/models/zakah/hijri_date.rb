# A day in a Hijri calendar; month runs 1 (Muharram) to 12 (Dhu al-Hijjah).
Zakah::HijriDate = Data.define(:year, :month, :day) do
  def formatted
    I18n.t("zakah.dates.hijri", day: day, month: I18n.t("zakah.dates.hijri_months").fetch(month - 1), year: year)
  end
end
