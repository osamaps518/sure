# The user's own rules: for each rule the madhabs differ on, one of the views
# a madhab holds. Each choice takes its value and sources from the first madhab
# listed for it, so a source is never copied. A rule left unchosen follows the
# default madhab; every other ruling is shared (Zakah::Madhabs::Base).
class Zakah::Madhabs::Custom < Zakah::Madhabs::Base
  # rule => option => the madhabs holding it.
  OPTIONS = {
    "worn_jewelry" => { "counted" => %w[hanafi], "exempt" => %w[maliki shafii hanbali] },
    "debt_method" => { "full" => %w[hanafi hanbali], "surplus_first" => %w[maliki], "none" => %w[shafii] },
    "hawl_break" => { "any_day" => %w[maliki shafii hanbali], "at_ends" => %w[hanafi] },
    "fitr_payment" => { "cash_allowed" => %w[hanafi], "food_only" => %w[maliki shafii hanbali] }
  }.freeze

  # Whether a stored choices hash holds only known rules and options.
  def self.valid_choices?(choices)
    choices.is_a?(Hash) && choices.all? { |rule, option| OPTIONS[rule.to_s]&.key?(option.to_s) }
  end

  # The option of each rule that the madhab's own ruling matches.
  def self.choices_of(madhab)
    profile = Zakah::Madhab.for(madhab)
    OPTIONS.to_h do |rule, options|
      [ rule, options.keys.find { |option| option_ruling(rule, option).value == profile.public_send(rule).value } ]
    end
  end

  def self.option_ruling(rule, option)
    Zakah::Madhab.for(OPTIONS.fetch(rule).fetch(option).first).public_send(rule)
  end

  def initialize(choices = {})
    @choices = choices.to_h.stringify_keys
  end

  def key = Zakah::Madhab::CUSTOM

  def custom? = true

  # The madhabs holding the chosen option, or nil when the rule wasn't chosen.
  def holders(rule)
    option = @choices[rule.to_s]
    OPTIONS.fetch(rule.to_s)[option] if option
  end

  def worn_jewelry = chosen(:worn_jewelry) || default_madhab.worn_jewelry

  def debt_method = chosen(:debt_method) || default_madhab.debt_method

  def hawl_break = chosen(:hawl_break) || default_madhab.hawl_break

  def fitr_payment = chosen(:fitr_payment) || default_madhab.fitr_payment

  private
    def chosen(rule)
      self.class.option_ruling(rule.to_s, @choices[rule.to_s]) if holders(rule)
    end

    def default_madhab = @default_madhab ||= Zakah::Madhab.for(ZakahSetting.column_defaults.fetch("madhab"))
end
