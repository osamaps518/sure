import { Controller } from "@hotwired/stimulus";

// Fills the custom rules form's choices with the views of the madhab picked
// in "Start from". presets: { madhab: { rule: option } }.
export default class extends Controller {
  static values = { presets: Object };

  startFrom(event) {
    const choices = this.presetsValue[event.target.value];
    if (!choices) return;

    for (const [rule, option] of Object.entries(choices)) {
      const radio = this.element.querySelector(
        `input[type="radio"][name="zakah_setting[custom_rules][${rule}]"][value="${option}"]`,
      );
      if (radio) radio.checked = true;
    }
  }
}
