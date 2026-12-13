import { Controller } from "@hotwired/stimulus"

// 秒数を "H:MM:SS" または "M:SS" 形式に整形して表示する
export default class extends Controller {
  static values = {
    seconds: Number,
  }

  connect() {
    this.render()
  }

  secondsValueChanged() {
    this.render()
  }

  render() {
    const seconds = Number.isFinite(this.secondsValue) ? this.secondsValue : 0
    this.element.textContent = this.formatSeconds(seconds)
  }

  formatSeconds(totalSeconds) {
    const sign = totalSeconds < 0 ? "-" : ""
    const s = Math.abs(Math.floor(totalSeconds))

    const hours = Math.floor(s / 3600)
    const minutes = Math.floor((s % 3600) / 60)
    const seconds = s % 60

    const mm = String(minutes).padStart(hours > 0 ? 2 : 1, "0")
    const ss = String(seconds).padStart(2, "0")

    if (hours > 0) {
      return `${sign}${hours}:${String(minutes).padStart(2, "0")}:${ss}`
    }

    return `${sign}${mm}:${ss}`
  }
}



