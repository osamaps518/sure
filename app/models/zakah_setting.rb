# One per user: zakah is individual, even when accounts are shared.
class ZakahSetting < ApplicationRecord
  belongs_to :user

  validates :madhab, inclusion: { in: -> { Zakah::Madhab.keys + [ Zakah::Madhab::CUSTOM ] } }
  validates :custom_madhab_name, length: { maximum: 50 }
  validate :hawl_start_on_is_valid
  validate :custom_rules_are_known

  normalizes :custom_madhab_name, with: ->(name) { name.strip.presence }

  def rules
    madhab == Zakah::Madhab::CUSTOM ? Zakah::Madhabs::Custom.new(custom_rules) : Zakah::Madhab.for(madhab)
  end

  # The choices the custom rules form shows: the saved ones, and for any rule
  # not chosen yet, the view of the madhab the user follows.
  def custom_choices
    base = madhab == Zakah::Madhab::CUSTOM ? ZakahSetting.column_defaults.fetch("madhab") : madhab
    Zakah::Madhabs::Custom.choices_of(base).merge(custom_rules)
  end

  # The user's own hawl start date, stamped as confirmed now; a blank date
  # clears both, so the page falls back to the date it finds.
  def confirm_hawl_start(date)
    self.hawl_start_on = date.presence
    self.hawl_confirmed_at = hawl_start_on && Time.current
    save
  end

  private
    # A failed cast is also nil, so check the input before treating it as a clear.
    def hawl_start_on_is_valid
      if hawl_start_on.nil? && hawl_start_on_before_type_cast.present?
        errors.add(:hawl_start_on, :invalid)
      elsif hawl_start_on && hawl_start_on > Date.current
        errors.add(:hawl_start_on, :in_future)
      end
    end

    def custom_rules_are_known
      errors.add(:custom_rules, :invalid) unless Zakah::Madhabs::Custom.valid_choices?(custom_rules)
    end
end
