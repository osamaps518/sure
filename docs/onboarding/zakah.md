# Estimating your Zakah

Sure can estimate the zakah due on your wealth from the accounts you already track. This guide walks through one estimate, from turning the page on to reading the result.

> **Important:** The Zakah page is a **preview** feature. It gives an estimate from the balances and prices Sure knows. It is not a fatwa. Check anything you are unsure about with a scholar you trust.

## 1. Open the Zakah page

1. Go to **Settings → Preferences**.
2. Turn on **preview features**. Zakah is a preview feature, so it stays hidden until you do.
3. Turn on **Zakah** ("Show a Zakah page in the sidebar, under Portfolio").
4. Click **Zakah** in the left sidebar. The page is available on desktop only.

The page has a summary card at the top, then five numbered steps: **Assets**, **Total**, **Debts**, **Nisab** and **Hawl**. Each step opens when you click it. A step that needs your attention opens by itself and shows a **"N to review"** badge.

## 2. Choose your madhab

The madhabs differ on a few rules, so pick yours first. Sure uses the **Maliki** view until you choose.

1. Click **Choose my madhab** at the top right of the page.
2. In **Start from**, pick Hanafi, Maliki, Shafi'i or Hanbali. The rules below fill in with that madhab's view:
   - **Jewelry that is worn**: counted or not counted.
   - **Debts you owe**: deducted in full, deducted after surplus assets, or not deducted.
   - **Wealth drops below nisab during the hawl**: whether the hawl breaks.
   - **Paying Zakat al-Fitr**: food only, or food or its cash value.
3. Leave the rules as they are to follow that madhab, or change one if you have a real need to. Give your rules a **Name** and click **Save**.

Each step on the page then shows which view it applied, with its sources.

## 3. Choose your accounts

Sure doesn't assume every account is yours, for example an account you manage for a parent.

1. Open the **Assets** step and click **Choose your accounts**.
2. Under **Assets**, tick **Mine** for each account you own.
3. Investment, property and other-asset accounts also need a **Kind**, for example "Shares held for trading" or "My home, or land not bought to resell". The kind decides whether and how the account is zakatable. Choose **Mixed, or not sure** if you don't know.
4. Under **Debts**, tick the debts that are yours.
5. Click **Save**.

The **Total** step then lists the zakatable value of each ticked asset, grouped by type, with the **Zakatable total** at the end.

> **Tip:** Interest isn't zakatable. If a balance includes interest you earned, the Assets step reminds you to take that interest out.

## 4. Review your debts

Open the **Debts** step to see what is deducted from your total. What happens depends on your madhab:

- **Hanafi and Hanbali** deduct your debts in full.
- **Shafi'i** doesn't deduct them.
- **Maliki** sets your debts against your **surplus** assets first. Click **Review your debts** and, for each ticked asset that isn't zakatable (your home or car, for example), say whether it is **a personal need** or **surplus to your needs**. Only the debt that surplus doesn't cover is deducted.

Interest you owe is never deducted. If a debt includes interest, only the rest of it should count.

## 5. Check the nisab

The **nisab** is the minimum wealth you must hold before zakah is due. Sure values it from the price of **85 g of gold** and **595 g of silver** and uses the lower of the two. The **Nisab** step shows both values, the price per gram and the date of the price.

Sure downloads gold, silver and exchange rate history the first time you open the page. While it does, the summary shows **Preparing your price history…**. Reload the page after a minute.

## 6. Confirm your hawl start

The **hawl** is one full Hijri year your wealth must stay above the nisab. Zakah is due when that year completes.

Sure looks through your balance history for the day your wealth first reached the nisab:

- If it **found a date**, the summary says "Found hawl start …" and shows the anniversary that date would give. Click **Review the date to confirm**, then **Confirm this date** in the Hawl step, or **Use a different date** if your own records say otherwise.
- If it **found no date**, click **Confirm your hawl start date** and enter the day your wealth first reached the nisab.

The Hawl step then shows the completion date in both calendars, for example "06-16-2026 (1 Muharram 1448 AH)". If your wealth falls below the nisab during the hawl, the step explains whether your madhab resets it.

## 7. Read the summary

Once every step is complete, the summary card at the top shows the result.

<img width="1366" height="857" alt="Zakah summary showing $500.00 due on $20,000.00 of net zakatable wealth, with a nisab of $595.00 valued in silver and a completed hawl." src="../screenshots/zakah-summary-desktop-light.webp" />

From top to bottom:

- **The status**: **Zakah due**, **Hawl pending**, **Below nisab** or **Estimate incomplete**.
- **The amount**: here $500.00, which is 2.5% of the net zakatable wealth held on the hawl anniversary. When the hawl hasn't completed yet, this shows the anniversary date instead.
- **Net zakatable wealth** (your zakatable total minus deducted debts) and the **Nisab**, with the metal it was valued in. The bar under them shows how close your wealth is to the nisab; it turns green once you reach it.
- **The ring** on the right shows how much of the hawl has passed.
- **The icon at the top right of the card** opens **How this amount was calculated** (or **Why no zakah is due**): the zakatable total, the debts deducted, the nisab and the 2.5% sum.

If AI chat is set up, the **?** button next to the status asks the assistant about your result.

### When the estimate is incomplete

If Sure is missing something it needs, the status reads **Estimate incomplete** and the amount shows a dash instead of a guess. A **Review N items** link takes you to the first step with a problem.

<img width="1400" height="1257" alt="Incomplete Zakah estimate: gold and silver prices are unavailable, so the nisab and the hawl are unknown." src="../screenshots/zakah-guidance-price-retry.webp" />

In this example, Sure couldn't download gold and silver prices:

- The **Nisab** step warns that the gold and silver prices are unavailable for the date, so the nisab is **Unknown**. It also says when the page will try the download again.
- Because the nisab is unknown, the **Hawl** step can't compare your wealth with it on that day.

**What to do:** wait until the time shown and reload the page. Sure retries the download, and the estimate completes once the prices arrive. If the hawl start is still unconfirmed, confirm it as in [step 6](#6-confirm-your-hawl-start).

Missing **balance history** works the same way. A warning such as "Savings has no balance history yet" or "Savings: its balance history starts on …" appears in the step it affects, with a **View account** link. Open the account and add its balance for the missing dates. If you know your wealth was above the nisab on your start date, you can also confirm the date from your own records.

## 8. Zakat al-Fitr

Below the steps, **Zakat al-Fitr** estimates the fitrah for the people you pay for. Enter how many people and, if your madhab allows paying cash, your local food price per kg (optional). Click **Calculate**. It shows the food to give, its cash value where cash is allowed, and when it is due: before the Eid prayer.
