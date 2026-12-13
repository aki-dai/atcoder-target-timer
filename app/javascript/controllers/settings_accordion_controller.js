import { Controller } from "@hotwired/stimulus"

// モバイルでは設定フォームをアコーディオン化し、タイマー表示後に自動で閉じる
export default class extends Controller {
  static targets = ["details", "timerPanel"]

  closeOnMobile(event) {
    if (!event.detail?.success) return

    if (!window.matchMedia("(max-width: 1023px)").matches) return

    if (this.hasDetailsTarget) {
      this.detailsTarget.open = false
    }

    if (this.hasTimerPanelTarget) {
      this.timerPanelTarget.scrollIntoView({ behavior: "smooth", block: "start" })
    }
  }
}


