# Applies a madhab's asset and debt rulings to one day's values. Pure: every
# amount arrives already converted into the report currency (Zakah::Ledger
# does that), so this class never touches the database or a rate.
class Zakah::Classifier
  # One included account on one day. total/cash/interest are Money in the
  # report currency, or nil when `gaps` says why; interest is zero when none
  # was entered. For a liability, `total` is the amount owed (positive) and
  # `interest` the interest owed inside it.
  AccountInput = Data.define(:account, :accountable_type, :asset_kind, :debt_offset, :total, :cash, :interest, :gaps) do
    def initialize(account:, accountable_type:, total:, interest:, cash: nil, asset_kind: nil, debt_offset: nil, gaps: [])
      super(account:, accountable_type:, total:, cash:, interest:, asset_kind:, debt_offset:, gaps: Array(gaps))
    end
  end

  LIABILITY_TYPES = %w[CreditCard Loan OtherLiability].freeze

  def self.call(...) = new(...).call

  def initialize(accounts:, rules:, currency:)
    @accounts = accounts
    @rules = rules
    @zero = Money.new(0, currency)
  end

  def call
    lines = accounts.map { |input| account_line(input) }

    eligible_debt = sum(lines, :debt)
    gaps = lines.flat_map(&:gaps)
    gaps += untagged_offset_gaps(lines) if eligible_debt.nil? || eligible_debt.positive?

    Zakah::NetWealth::Breakdown.new(
      lines: lines,
      # A line under review may be zakatable, so its unknown value makes the total unknown.
      zakatable_total: sum(lines, :zakatable, :review),
      eligible_debt: eligible_debt,
      surplus_assets: surplus(lines),
      earned_interest: sum_interest(lines, :zakatable, :exempt, :review),
      interest_owed: sum_interest(lines, :debt),
      gaps: gaps.uniq
    )
  end

  private
    attr_reader :accounts, :rules, :zero

    def account_line(input)
      return debt_line(input) if LIABILITY_TYPES.include?(input.accountable_type)
      return review_line(input, nil, :asset_kind_unknown) if input.asset_kind == "unknown"

      key = ruling_key_for(input)
      return review_line(input, nil, :asset_kind_missing) if key.nil?

      gaps = input.gaps
      case rules.assets.fetch(key).value
      when :full_balance, :market_value
        zakatable_line(input, key, input.total, gaps)
      when :cash_only
        # Only the cash part (taken as the dividends) counts; the holdings'
        # market value is non-zakatable and can still offset debt.
        exempt = (input.total - input.cash if input.total && input.cash)
        zakatable_line(input, key, input.cash, gaps).with(exempt_value: exempt && [ exempt, zero ].max)
      when :exempt
        line(input, role: :exempt, key: key, value: zero, exempt_value: input.total, interest: input.interest, gaps: gaps)
      when :pure_gold_weight
        # An account balance is a value, not a weight of pure gold.
        review_line(input, key, :metal_weight_missing)
      when :review
        review_line(input, key, :needs_review)
      else
        raise ArgumentError, "unknown asset treatment: #{rules.assets.fetch(key).value.inspect}"
      end
    end

    # Which ruling applies, from the account type and the user's tag. nil means
    # the user has to tag the account first.
    def ruling_key_for(input)
      case input.accountable_type
      when "Depository" then :depository
      when "Crypto" then :crypto
      when "Vehicle" then :vehicle
      when "Investment"
        input.asset_kind.in?(%w[trading long_term_fixed mutual_fund]) ? input.asset_kind.to_sym : nil
      when "Property"
        input.asset_kind.in?(%w[for_resale not_for_resale]) ? input.asset_kind.to_sym : nil
      when "OtherAsset"
        case input.asset_kind
        when "savings_gold", "worn_jewelry", "special_occasion_jewelry" then input.asset_kind.to_sym
        when "for_resale" then :trade_goods
        when "other" then :other_asset
        end
      end
    end

    def zakatable_line(input, key, value, gaps)
      interest = input.interest
      # An overdrawn asset is money owed, so it joins the debts.
      return line(input, role: :debt, key: key, value: -value, interest: zero, gaps: gaps) if value&.negative?
      return line(input, role: :zakatable, key: key, gaps: gaps + [ gap(:interest_exceeds_value, input.account) ]) if value && interest && interest > value

      # The interest inside a balance is not zakah: it is given away.
      line(input, role: :zakatable, key: key, value: (value - interest if value && interest), interest: interest, gaps: gaps)
    end

    # Listed, with no value, until the user or a scholar settles how it counts.
    # Its interest is given away whatever the ruling.
    def review_line(input, key, reason)
      line(input, role: :review, key: key, interest: input.interest, gaps: input.gaps + [ gap(reason, input.account) ])
    end

    # Due and deferred debts alike; interest owed is not deducted.
    def debt_line(input)
      interest = input.interest
      owed = input.total
      gaps = input.gaps
      gaps += [ gap(:interest_exceeds_value, input.account) ] if owed && interest&.positive? && interest > owed
      value = (owed - interest if owed && interest && gaps.empty?)
      line(input, role: :debt, key: :debt, value: value, interest: interest, gaps: gaps)
    end

    def line(input, role:, key:, value: nil, exempt_value: nil, interest: nil, gaps: [])
      Zakah::NetWealth::Line.new(account: input.account, role: role, ruling_key: key, value: value,
                                 exempt_value: exempt_value, interest: interest, debt_offset: input.debt_offset,
                                 gaps: gaps)
    end

    # An untagged non-zakatable asset makes the estimate incomplete only when
    # there is debt it might have to absorb.
    def untagged_offset_gaps(lines)
      lines.select { |line| holds_exempt_value?(line) && line.debt_offset.nil? && line.exempt_value != zero }
           .map { |line| gap(:debt_offset_missing, line.account) }
    end

    # Only non-zakatable value tagged surplus offsets debt, never personal
    # need. A zakatable balance is never surplus, whatever its tag.
    def surplus(lines)
      values = lines.select { |line| holds_exempt_value?(line) && line.debt_offset == "surplus" }.map(&:exempt_value)
      return nil if values.any?(&:nil?)

      values.reduce(zero, :+)
    end

    # A wholly exempt asset, or the non-cash part of a :cash_only account.
    def holds_exempt_value?(line)
      line.role == :exempt || (line.role == :zakatable && !line.exempt_value.nil?)
    end

    # nil when any line of the roles has no value: an unknown part makes the
    # total unknown, never smaller.
    def sum(lines, *roles)
      values = lines.select { |line| roles.include?(line.role) }.map(&:value)
      return nil if values.any?(&:nil?)

      values.reduce(zero, :+)
    end

    def sum_interest(lines, *roles)
      values = lines.select { |line| roles.include?(line.role) }.map(&:interest)
      return nil if values.any?(&:nil?)

      values.reduce(zero, :+)
    end

    def gap(reason, subject) = Zakah::Gap.new(reason: reason, subject: subject)
end
