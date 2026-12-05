import { Controller } from "@hotwired/stimulus";

export default class extends Controller {
  open(event) {
    const target = document.getElementById(event.currentTarget.hash.slice(1));
    const disclosure = target?.closest("details");
    if (disclosure) disclosure.open = true;
  }
}
