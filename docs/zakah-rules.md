# Zakah: rules, sources, assumptions and known limits

This page explains how the Zakah page works out its estimate: the rules it applies, where each rule comes from, what it assumes, and what it can't do yet. For a step-by-step guide to using the page, see [Estimating your Zakah](onboarding/zakah.md).

> **Not a fatwa.** The Zakah page is a preview feature. It applies published rulings to the balances and prices Sure knows. Users should check anything they are unsure about with a scholar they trust.

Fatwas are cited by site, language and number. For example, `en/470932` is `https://www.islamweb.net/en/fatwa/470932/`, and `ar/140040` is an Arabic Islamweb fatwa. Links were checked on 2026-12-04 and 2026-12-05.

## Contents

- [Who sees the page](#who-sees-the-page)
- [How the estimate is worked out](#how-the-estimate-is-worked-out)
- [Rules](#rules)
- [Sources](#sources)
- [Assumptions](#assumptions)
- [Known limits](#known-limits)
- [Where the rules live in the code](#where-the-rules-live-in-the-code)

## Who sees the page

Zakah is optional. The page is off by default and stays hidden until the user turns on preview features and then **Zakah** in **Settings → Preferences**. Users who don't pay zakah, including non-Muslims, never see it.

## How the estimate is worked out

The page has five steps (Assets, Total, Debts, Nisab, Hawl) and a summary:

```
deductible = the debt your madhab deducts (see Debts)
net        = max(zakatable_total - deductible, 0)
zakah      = net × 2.5%   when the hawl is complete and net >= nisab
```

Everything is valued on the hawl anniversary (or today, while the hawl is still running). Otherwise the summary shows **Hawl pending**, **Below nisab** or **Estimate incomplete**, and lists what is missing. A missing value makes the estimate incomplete; it is never counted as 0.

## Rules

### Rate and nisab

| Rule | What the app does | Source |
|---|---|---|
| Rate | 2.5% of the whole net amount, not just the part above nisab | en/470932 |
| Nisab | The lower of 85 g of gold and 595 g of silver, valued in the family currency | en/470932, ar/275011 |
| Combining for nisab | Cash, gold, silver and trade goods (including shares held for trading) are added together to reach one nisab | en/401332, en/81848, ar/331138, ar/484021, ar/140040 |

Gold and silver prices are the stored XAU and XAG exchange rates (per troy ounce, divided by 31.1034768 for grams). A price may be up to 5 days older than the day it values; a price dated after that day is never used. The page shows both nisab values, the one it used, and each price's date.

### Assets

Sure can't tell why the user holds an account, so the user ticks the accounts that are theirs and gives investment, property and other-asset accounts a **kind**. The kind, or for some accounts the type alone, decides the ruling.

| Asset | Sure account | What counts | Source |
|---|---|---|---|
| Bank balances and cash | `Depository` | The full balance | en/401332, en/89755 |
| Shares held for trading | `Investment`, kind "Shares held for trading" | Market value | en/20049, en/84386 |
| Mutual funds | `Investment`, kind "Mutual fund" | Market value | en/101614 |
| Long-term shares in a company whose assets are fixed | `Investment`, kind "Long-term shares…" | Only the cash in the account (the dividends), not the shares | en/142781 |
| Land bought to resell | `Property`, kind "Land bought to resell" | Market value | en/344731 |
| Your home, or land not bought to resell | `Property`, kind "My home…" | Not zakatable | en/344731 |
| A car | `Vehicle` | Not zakatable | en/87557 |
| Jewelry that is worn | `OtherAsset`, kind "Jewelry that is worn" | Depends on the madhab (see [Madhabs](#madhabs)) | en/82925, ar/208903, en/516292 |
| Gold kept as savings | `OtherAsset`, kind "Gold kept as savings" | Pure gold weight. The app can't value it yet, so the estimate is incomplete | en/401332 |
| Pensions, 401(k), IRAs and similar plans | `Investment` that is tax-deferred, or a Roth 401(k), Roth IRA, NPS, APY or EPF | **Needs review**: it depends on the contract and on whether the money can be reached | en/381421, en/83679, en/338818, en/88934 |
| Crypto | `Crypto` | **Needs review**: Islamweb gives no ruling and cites a fiqh council calling for more study | en/525448, ar/441481 |

An account marked "Mixed, or not sure" or "Something else" makes the estimate incomplete until the user picks a kind.

### Interest you earned

Interest is not zakah and is never added to the zakah due. All of it must be given away (en/89755). The Assets step reminds the user to take interest out of a balance that includes it.

### Debts you owe

The user ticks the debts that are theirs (`CreditCard`, `Loan` and `OtherLiability` accounts). The balance owed counts; an unused credit limit does not. Due and deferred debts are treated alike (en/350707), and interest owed is never deducted (ar/137557). How much is deducted depends on the madhab:

| Madhab | Rule | Source |
|---|---|---|
| Hanafi, Hanbali | Deducted in full | Dar al-Ifta 15928 |
| Maliki (default) | Set against surplus assets that aren't zakatable first; only the part they don't cover is deducted. The user marks each such asset as a personal need or surplus. Debt is never set against the user's home or the car they need | Dar al-Ifta 15928, en/298531, en/116828, en/87557 |
| Shafi'i | Not deducted (the school's preferred view, al-azhar) | Dar al-Ifta 15928 |

### Hawl

| Rule | What the app does | Source |
|---|---|---|
| Calendar | One Hijri year in the Umm al-Qura calendar. A solar year shortchanges the poor | en/49483 |
| Start | The first day the net wealth reached nisab. The app proposes a date from balance history, and the user confirms it or enters their own | ar/364963, ar/140040 |
| Money gained during the year | Joins the running hawl: zakah is paid on everything held on the anniversary. This is the easier of the two allowed ways, and the better one for the poor | en/49483, ar/140040, ar/50009, ar/3922 |
| A drop below nisab | Depends on the madhab (see [Madhabs](#madhabs)) | en/151353, IslamicPortal 175831, IslamOnline |
| When it is checked | On the anniversary itself. Once the hawl completes, zakah is a debt, and paying late never cancels it. A nisab that rises after the anniversary changes nothing | ar/140241, ar/288091, ar/218485 |
| Gold held as gold | The zakah owed is 2.5% of the grams; paid late in cash, it is valued at the gold price on the payment day | ar/140241 |

A day the app can't value can't start a hawl. The app proposes a start only after a day valued below nisab. If the history runs out or has a gap first, it shows the earliest day it can check and asks the user to enter the start.

### Madhabs

The user picks a madhab with **Choose my madhab**. Maliki is the default. The four schools differ here on four rules; everything else is shared and cites Islamweb.

| Rule | Hanafi | Maliki | Shafi'i | Hanbali |
|---|---|---|---|---|
| Jewelry that is worn | Zakatable, at the account's value | Not zakatable | Not zakatable (al-asahh) | Not zakatable (zahir al-madhhab) |
| Debts you owe | Deducted in full | Set against surplus assets first | Not deducted | Deducted in full |
| Wealth drops below nisab during the hawl | The hawl continues: nisab is needed only at the start and the end, and only losing all the wealth breaks it | The hawl breaks | The hawl breaks | The hawl breaks |
| Paying Zakat al-Fitr | Food, or its cash value | Food only | Food only | Food only |

Sources: jewelry en/82925 (Hanafi), ar/208903 and en/516292 (the others). Debts Dar al-Ifta 15928, which covers all four. Hawl IslamicPortal 175831 and IslamOnline (Hanafi), en/151353 and IslamOnline (the others). Zakat al-Fitr ar/71201, ar/40882.

Each step whose rule differs from the Maliki default shows one line naming the view and its sources.

**Your own rules.** A user can save their own rules: a name and one choice for each of the four rules. Each option is a view one of the madhabs holds and keeps that madhab's sources; "Start from" fills the choices from a madhab. The rate, nisab and calendar can't be changed. The form notes that mixing views (talfiq) is allowed only for a real need, not to pick the easiest view each time (Dar al-Ifta research 2393).

### Zakat al-Fitr

A separate card under the five steps. It is per person, not based on wealth, so it is never added to the zakah due and nothing is saved.

| Rule | What the app does | Source |
|---|---|---|
| Amount | One sa' of staple food per person, taken as 3 kg. Other estimates give 2.04 to 2.5 kg; 3 kg is the safer figure | ar/274612, ar/40882, en/81656 |
| Who for | Yourself and those you support. The user enters how many people (1 to 50) | en/84612 |
| Cash | Shown only where the madhab allows it (Hanafi, or own rules that chose it): A$20 per person from Islamic Relief Australia 2026 (the same as the Australian Fatwa Council's figure for 1447H), or the user's own food price per kg | ar/71201, Islamic Relief Australia |
| When | Before the Eid prayer, on the next 1 Shawwal in the Umm al-Qura calendar | ar/26574 |

### Families estimate

When zakah is due, the summary says how many families it could feed for a month, priced at Islamic Relief Australia's A$99 Ramadan food pack (a family of up to five for a month). This is a charity estimate, not a fiqh rule.

## Sources

**Islamweb** ([islamweb.net](https://www.islamweb.net/)) is the main source. It is a fatwa site, not a madhab, so it is cited but not offered as a choice.

- English: [en/20049](https://www.islamweb.net/en/fatwa/20049/), [en/49483](https://www.islamweb.net/en/fatwa/49483/), [en/81656](https://www.islamweb.net/en/fatwa/81656/), [en/81848](https://www.islamweb.net/en/fatwa/81848/), [en/82925](https://www.islamweb.net/en/fatwa/82925/), [en/83679](https://www.islamweb.net/en/fatwa/83679/), [en/84386](https://www.islamweb.net/en/fatwa/84386/), [en/84612](https://www.islamweb.net/en/fatwa/84612/), [en/87557](https://www.islamweb.net/en/fatwa/87557/), [en/88934](https://www.islamweb.net/en/fatwa/88934/), [en/89755](https://www.islamweb.net/en/fatwa/89755/), [en/101614](https://www.islamweb.net/en/fatwa/101614/), [en/116828](https://www.islamweb.net/en/fatwa/116828/), [en/142781](https://www.islamweb.net/en/fatwa/142781/), [en/151353](https://www.islamweb.net/en/fatwa/151353/), [en/298531](https://www.islamweb.net/en/fatwa/298531/), [en/338818](https://www.islamweb.net/en/fatwa/338818/), [en/344731](https://www.islamweb.net/en/fatwa/344731/), [en/350707](https://www.islamweb.net/en/fatwa/350707/), [en/381421](https://www.islamweb.net/en/fatwa/381421/), [en/401332](https://www.islamweb.net/en/fatwa/401332/), [en/470932](https://www.islamweb.net/en/fatwa/470932/), [en/516292](https://www.islamweb.net/en/fatwa/516292/), [en/525448](https://www.islamweb.net/en/fatwa/525448/)
- Arabic: [ar/3922](https://www.islamweb.net/ar/fatwa/3922/), [ar/26574](https://www.islamweb.net/ar/fatwa/26574/), [ar/40882](https://www.islamweb.net/ar/fatwa/40882/), [ar/50009](https://www.islamweb.net/ar/fatwa/50009/), [ar/71201](https://www.islamweb.net/ar/fatwa/71201/), [ar/137557](https://www.islamweb.net/ar/fatwa/137557/), [ar/140040](https://www.islamweb.net/ar/fatwa/140040/), [ar/140241](https://www.islamweb.net/ar/fatwa/140241/), [ar/208903](https://www.islamweb.net/ar/fatwa/208903/), [ar/218485](https://www.islamweb.net/ar/fatwa/218485/), [ar/274612](https://www.islamweb.net/ar/fatwa/274612/), [ar/275011](https://www.islamweb.net/ar/fatwa/275011/), [ar/288091](https://www.islamweb.net/ar/fatwa/288091/), [ar/298459](https://www.islamweb.net/ar/fatwa/298459/), [ar/331138](https://www.islamweb.net/ar/fatwa/331138/), [ar/364963](https://www.islamweb.net/ar/fatwa/364963/), [ar/441481](https://www.islamweb.net/ar/fatwa/441481/), [ar/484021](https://www.islamweb.net/ar/fatwa/484021/)

Islamweb has no single fatwa comparing the four schools on debts or on a drop below nisab, so those rules also cite:

- [Dar al-Ifta al-Misriyya 15928](https://www.dar-alifta.org/ar/fatwa/details/15928) (debts, all four schools) and [research 2393](https://www.dar-alifta.org/ar/fatwaresearch/details/2393/) (talfiq)
- [IslamOnline: "النصاب أثناء الحول"](https://fiqh.islamonline.net/%D8%A7%D9%84%D9%86%D8%B5%D8%A7%D8%A8-%D8%A3%D8%AB%D9%86%D8%A7%D8%A1-%D8%A7%D9%84%D8%AD%D9%88%D9%84/) (nisab during the hawl)
- [IslamicPortal 175831](https://islamqa.org/hanafi/islamicportal/175831/wealth-decreases-to-less-than-nisab-during-the-year/) (Hanafi hawl)

Charity figures, not fiqh rulings:

- [Islamic Relief Australia: Zakat al-Fitr 2026](https://islamicrelief.org.au/zakat-al-fitr-in-australia-what-it-is-how-much-to-pay-and-when-to-give/) (A$20 per person)
- [Islamic Relief Australia: Ramadan food packs](https://islamicrelief.org.au/our-work/islamic-giving/ramadan-food-packs/) (A$99 per family per month)

## Assumptions

- **The user owns what they tick.** Sure doesn't assume every account is the user's (it may be a parent's account they manage), and it can't tell intention, so the user ticks their accounts and gives each one a kind.
- **Balances are right.** The estimate is only as good as the balances in Sure. Balance history is used to propose a hawl start, but it isn't trusted on its own: an account counts as 0 before its first balance row, and opening balances default to two years back. The user confirms the start date.
- **A Hijri day is a whole Gregorian date.** A Hijri day begins at sunset, but the dates users enter have no time of day.
- **A missing day 30.** When the anniversary month has no 30th, the hawl ends on that month's last day. This is an app convention, not a fiqh ruling, and it still needs a scholar's confirmation. It can bring the anniversary forward by at most one day.
- **Prices up to 5 days old.** Weekends and holidays have no prices, so a price up to 5 days older than the day is used.
- **Maliki is the default.** Until the user picks a madhab, the Maliki view applies.
- **Worn jewelry is valued as an account.** Where jewelry is zakatable (Hanafi), it counts at the account's value, not by the weight and purity of its gold.
- **Zakat al-Fitr is 3 kg and A$20.** Both are the safer, higher figures. A$20 is an Australian charity's figure, converted with stored rates.

## Known limits

- **Not every kind of wealth.** Livestock, crops and fruit (due at harvest, without a hawl) are not covered (ar/298459). Neither is money owed to the user: there is no place to enter it.
- **Gold and silver by weight.** Sure has no field for grams or karat, so "Gold kept as savings" can't be valued and makes the estimate incomplete.
- **Pensions and crypto need review.** The page marks them and leaves the estimate incomplete while they are ticked. It doesn't treat stablecoins as cash or value crypto as trade goods, as some scholars do, because Islamweb gives no ruling.
- **Rental property and work vehicles.** There is no kind for a rented home or a car used for work. Their value isn't counted; the rent or income counts only once it sits in a ticked bank account.
- **Interest inside a balance.** The app can't separate earned interest from a balance, or interest owed from a debt. The user has to adjust those amounts.
- **One hawl for all wealth.** The app doesn't offer a separate hawl for each salary or gain, and it doesn't support paying early (ta'jil) or tracking payments already made.
- **Price history.** The page never calls a price provider. A background import downloads gold, silver and exchange-rate history the first time the page opens, and the estimate is incomplete until it arrives. There are no manual prices.
- **The calendar table has an end.** Dates outside the Umm al-Qura table are reported as a gap, not guessed.
- **Combining gold and silver.** The app always combines them for nisab. The Shafi'i school doesn't, but paper money makes that hard to apply, so it is left out.
- **The default madhab is fixed.** It is Maliki for everyone, not chosen by country.
- **English only, desktop only.** There is no Arabic or right-to-left layout, and the page is available on desktop only.
- **The AI chat explains, it doesn't decide.** The chat's zakah tool answers only from the page's report and its sources, never calculates zakah or extends a ruling, and suggests asking a scholar otherwise.

## Where the rules live in the code

| What | Where |
|---|---|
| Shared rulings and their sources | `app/models/zakah/madhabs/base.rb` |
| Each madhab's rulings | `app/models/zakah/madhabs/{hanafi,maliki,shafii,hanbali}.rb` |
| The user's own rules | `app/models/zakah/madhabs/custom.rb` |
| Which ruling an account falls under | `app/models/zakah/classification.rb` |
| Net wealth, debts and the formula | `app/models/zakah/net_wealth.rb`, `app/models/zakah/calculator.rb` |
| Nisab and metal prices | `app/models/zakah/nisab.rb`, `app/models/zakah/metal_price.rb` |
| Hawl and the Umm al-Qura calendar | `app/models/zakah/hawl.rb`, `app/models/zakah/calendars/umm_al_qura.rb`, `config/zakah/umm_al_qura.yml` |
| Zakat al-Fitr and the families estimate | `app/models/zakah/fitr.rb`, `app/models/zakah/family_food.rb` |
| The AI chat tool | `app/models/assistant/function/get_zakah.rb` |

A new rule should be a ruling with its sources in a madhab profile, and the code should read the ruling instead of hard-coding it. Update this page in the same pull request.
