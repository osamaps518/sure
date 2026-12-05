# Presentation for the Zakah page and its forms.
module ZakahHelper
  STEP_ORDER = %i[assets total debts nisab hawl].freeze
  GAP_OWNERS = {
    missing_debt_offset: :debts,
    missing_metal_quote: :nisab,
    missing_anniversary: :hawl,
    hawl_day_unknown: :hawl,
    hawl_history_limit: :hawl,
    hawl_start_unconfirmed: :hawl,
    outside_calendar_range: :hawl
  }.freeze
  AMOUNT_OWNERS = {
    zakatable_total: :total,
    eligible_debt: :debts,
    surplus_assets: :debts,
    nisab_threshold: :nisab
  }.freeze

  def zakah_step_anchor(key) = "zakah-step-#{key}"

  def zakah_step_number(key) = STEP_ORDER.index(key) + 1

  def zakah_hawl_figure(hawl)
    return format_date(hawl.anniversary_on) if hawl.anniversary_on
    return t("zakah.hawl.below_today_short") if hawl.below_nisab_today

    t("zakah.unknown_amount")
  end

  def zakah_gap_groups(breakdown:, net:, nisab:, comparison:, hawl:, history:, result:, preparing_prices:)
    step_gaps = {
      assets: breakdown.asset_lines.flat_map(&:gaps),
      total: breakdown.total_gaps,
      debts: breakdown.debt_lines.flat_map(&:gaps) + breakdown.debt_gaps + net.surplus_applied.gaps + net.deductible.gaps,
      nisab: nisab.gaps + net.net.gaps + comparison.gaps,
      hawl: hawl.gaps + (history&.gaps || [])
    }
    # Prefer valuation-day gaps when one subject has the same gap in older history.
    valuation_gaps = step_gaps.except(:hawl).values.flatten + breakdown.gaps + breakdown.amount_gaps.values.flatten
    hidden_reasons = preparing_prices ? zakah_preparing_gap_reasons(hawl.gaps) : []
    visible_gaps = (valuation_gaps + step_gaps.fetch(:hawl) + result.gaps).reject { |gap| hidden_reasons.include?(gap.reason) }
    by_owner = visible_gaps.uniq { |gap| [ gap.reason, gap.subject ] }.group_by { |gap| zakah_gap_owner(gap) }

    STEP_ORDER.index_with do |step|
      owners = step_gaps.fetch(step).filter_map { |gap| zakah_gap_owner(gap) unless hidden_reasons.include?(gap.reason) }
      { owned: by_owner.fetch(step, []), inherited: STEP_ORDER & (owners - [ step ]) }
    end
  end

  def zakah_gap_count(groups) = groups.values.sum { |group| group.fetch(:owned).size }

  def zakah_first_gap_step(groups) = STEP_ORDER.find { |step| groups.fetch(step).fetch(:owned).any? }

  def zakah_gap_action(gap)
    case gap.reason
    when :missing_asset_kind, :unclassified_asset
      { text: t("zakah.gap_actions.choose_kind"), href: edit_zakah_accounts_path, frame: :modal }
    when :before_history, :no_balance_history, :missing_fx_rate, :negative_cash, :needs_review, :needs_gold_weight, :unsupported_currency
      if gap.subject.is_a?(Account) && gap.subject.persisted? && !gap.subject.pending_deletion?
        { text: t("zakah.gap_actions.view_account"), href: account_path(gap.subject), frame: :_top }
      end
    end
  end

  # A gap's reason as a sentence, naming its subject and date when known.
  def zakah_gap_message(gap)
    account = gap.subject if gap.subject.is_a?(Account)
    metal = t("zakah.metals.#{gap.subject}") if gap.reason == :missing_metal_quote
    t("zakah.gaps.#{gap.reason}", account: account&.name, metal: metal, date: gap.on && format_date(gap.on))
  end

  def zakah_amount(money) = money ? format_money(money) : t("zakah.unknown_amount")

  def zakah_wealth_bar(net, threshold)
    return unless net && threshold&.positive?

    maximum = [ net.amount, threshold.amount ].max
    {
      net_percent: (net.amount / maximum * 100).clamp(0, 100).round(2).to_f,
      threshold_percent: (threshold.amount / maximum * 100).clamp(0, 100).round(2).to_f,
      reached: net.amount >= threshold.amount
    }
  end

  def zakah_hawl_progress(hawl, today)
    return unless hawl.confirmed_start_on && hawl.anniversary_on

    days = (hawl.anniversary_on - hawl.confirmed_start_on).to_i
    return unless days.positive?

    elapsed = (today - hawl.confirmed_start_on).to_i.clamp(0, days)
    { days: days, elapsed: elapsed, percent: elapsed * 100 / days, complete: elapsed == days }
  end

  def zakah_treatment_label(treatment) = t("zakah.treatments.#{treatment || :unknown}")

  # Step 2's sections: the lines zakatable_total adds up, grouped by asset
  # ruling in the madhab's order. A subtotal is nil while a value is unknown.
  def zakah_total_sections(breakdown, rules)
    groups = breakdown.total_lines.group_by(&:ruling_key)
    rules.assets.keys.filter_map do |key|
      lines = groups[key] or next
      values = lines.map(&:value)
      { key: key, lines: lines, subtotal: (values.reduce(:+) if values.all?) }
    end
  end

  # The kind the user gives an account, or the type that decides its ruling.
  def zakah_ruling_key_label(key)
    kinds = ZakahAccountSetting::ASSET_KINDS.values.flatten
    kinds.include?(key.to_s) ? t("zakah.asset_kinds.#{key}") : t("zakah.total.sections.#{key}")
  end

  def zakah_asset_kind_options(account)
    Zakah::Classification.kind_choices(account).map { |kind| [ t("zakah.asset_kinds.#{kind}"), kind ] }
  end

  # How an account's type alone decides its ruling, where the form asks no kind.
  def zakah_type_ruling_label(account, rules)
    treatment = Zakah::Classification.treatment(account, nil, rules)
    zakah_treatment_label(treatment) if treatment
  end

  # A reason beside the ruling (treatment): a needs-review ruling comes from
  # the account type, and an untyped investment may be a pension.
  def zakah_ruling_hint(account, treatment)
    hint = if treatment == :review && Zakah::Classification.ruling_key(account, nil)
      t("zakah.lines.type_ruling")
    elsif account.investment? && account.subtype.blank?
      t("zakah.lines.pension_hint")
    end
    tag.span(hint, class: "block text-xs text-secondary") if hint
  end

  def zakah_surplus_first?(rules) = rules.debts.value.fetch(:method) == :surplus_first

  def zakah_madhab_name(key) = t("zakah.madhabs.names.#{key}")

  def zakah_custom_madhab_name(setting) = setting.custom_madhab_name || t("zakah.madhabs.default_custom_name")

  # The picker's choices; the user's own rules appear once they have any.
  def zakah_madhab_items(setting)
    items = Zakah::Madhab.keys.map do |key|
      label = key == ZakahSetting.column_defaults.fetch("madhab") ? t("zakah.madhabs.default_option", name: zakah_madhab_name(key)) : zakah_madhab_name(key)
      { value: key, label: label }
    end
    if setting.custom_rules.present? || setting.madhab == Zakah::Madhab::CUSTOM
      items << { value: Zakah::Madhab::CUSTOM, label: zakah_custom_madhab_name(setting) }
    end
    items
  end

  # One line under a card when the rules followed differ from the default
  # madhab's on a rule (worn_jewelry, debt_method or hawl_break): what the rule
  # is, whose view it is, and its sources.
  def zakah_rule_note(rules, rule)
    ruling = rules.public_send(rule)
    return if ruling.value == Zakah::Madhab.for(ZakahSetting.column_defaults.fetch("madhab")).public_send(rule).value

    view = (rules.custom? ? rules.holders(rule) : [ rules.key ]).map { |key| zakah_madhab_name(key) }.to_sentence
    who = t(rules.custom? ? "zakah.rule_notes.your_choice" : "zakah.rule_notes.madhab_view", view: view)
    render "zakah/rule_note", who: who, rule: t("zakah.rule_notes.#{rule}.#{ruling.value}"), sources: ruling.sources
  end

  # An option of the custom rules form, naming the madhabs that hold it.
  def zakah_custom_option_label(rule, option)
    holders = Zakah::Madhabs::Custom::OPTIONS.fetch(rule).fetch(option).map { |key| zakah_madhab_name(key) }.to_sentence
    t("zakah.custom_madhabs.edit.option", option: t("zakah.custom_madhabs.edit.options.#{rule}.#{option}"), holders: holders)
  end

  # What "Start from" fills in for each madhab.
  def zakah_custom_presets = Zakah::Madhab.keys.index_with { |key| Zakah::Madhabs::Custom.choices_of(key) }

  def zakah_rate(rules) = number_to_percentage(rules.rate.value * 100, precision: 2, strip_insignificant_zeros: true)

  # Debts are ticked in the accounts form, not the debts form.
  def zakah_select_debts_note
    link = render(DS::Link.new(text: t("zakah.debts.accounts_link"), href: edit_zakah_accounts_path, variant: :default, frame: :modal))
    tag.p(t("zakah.debts.select_debts_html", accounts_link: link), class: "text-sm text-secondary")
  end

  def zakah_debt_offset_options
    ZakahAccountSetting::DEBT_OFFSETS.map { |offset| [ t("zakah.debt_offsets.#{offset}"), offset ] }
  end

  # A Gregorian date in the family's date format, with its Hijri date when known.
  def zakah_date(date, hijri)
    gregorian = format_date(date)
    return gregorian if hijri.nil?

    t("zakah.dates.both", gregorian: gregorian, hijri: zakah_hijri_date(hijri))
  end

  def zakah_hijri_date(hijri)
    t("zakah.dates.hijri", day: hijri.day, month: t("zakah.dates.hijri_months").fetch(hijri.month - 1), year: hijri.year)
  end

  # How many families the zakah due could feed; nil unless zakah is due.
  def zakah_family_food(result)
    Zakah::FamilyFood.for(result.due, on: result.anniversary_on) if result.status == :due
  end

  # The cash value where the madhab allows paying it, else the food.
  def zakah_fitr_figure(fitr)
    cash = fitr.cash_value if fitr.cash_allowed?
    cash ? format_money(cash) : t("zakah.fitr.kg", kg: fitr.total_kg)
  end

  # Whose view the payment rule is. Custom rules name the user's choice, or
  # the default madhab when they made none.
  def zakah_fitr_note(fitr)
    rules = fitr.rules
    holders = rules.holders(:fitr_payment) if rules.custom?
    view = (holders || [ rules.custom? ? ZakahSetting.column_defaults.fetch("madhab") : rules.key ]).map { |key| zakah_madhab_name(key) }.to_sentence
    who = t(holders ? "zakah.rule_notes.your_choice" : "zakah.rule_notes.madhab_view", view: view)
    render "zakah/rule_note", who: who, rule: t("zakah.rule_notes.fitr_payment.#{fitr.payment.value}"), sources: fitr.payment.sources
  end

  private
    def zakah_gap_owner(gap)
      return AMOUNT_OWNERS.fetch(gap.subject, :hawl) if gap.reason == :missing_amount

      GAP_OWNERS.fetch(gap.reason, :assets)
    end

    # When the blocking hawl day only lacks metal prices, the preparing notice
    # explains both the missing quotes and the comparison they prevent.
    def zakah_preparing_gap_reasons(hawl_gaps)
      reasons = hawl_gaps.map(&:reason)
      if reasons.include?(:missing_metal_quote) && (reasons - %i[missing_metal_quote hawl_day_unknown]).empty?
        %i[missing_metal_quote hawl_day_unknown]
      else
        %i[missing_metal_quote]
      end
    end
end
