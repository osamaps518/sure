module ZakahHelper
  # A figure, or "Unknown" when its inputs are incomplete. Never "0".
  def zakah_money(money)
    money ? format_money(money) : t("zakah.unknown_amount")
  end

  # One gap as a sentence, naming its subject (an account, a currency) and
  # date where it has them.
  def zakah_gap_message(gap)
    t("zakah.gaps.#{gap.reason}", subject: zakah_subject_name(gap.subject), on: gap.on && l(gap.on, format: :long))
  end

  # How a line counts: its role and, once tagged, the ruling applied.
  def zakah_line_note(line)
    return t("zakah.roles.#{line.role}_untagged") if line.ruling_key.nil?

    t("zakah.roles.#{line.role}", ruling: t("zakah.rulings.#{line.ruling_key}"))
  end

  private
    def zakah_subject_name(subject)
      case subject
      when nil then nil
      when Account then subject.name
      else t("zakah.subjects.#{subject}", default: subject.to_s)
      end
    end
end
