import { Controller } from "@hotwired/stimulus"

// 区分線形: 0~250→0~300秒, 250~750→300~3600秒, 750~1000→3600~7200秒。表示は「X時間Y分Z秒」、送信は秒。
const MIN_SEC = 0
const MAX_SEC = 7200  // 2時間

export default class extends Controller {
  static targets = ["rangeInput", "hiddenInput", "display"]

  connect() {
    this.syncFromHidden()
    this.rangeInputTarget.addEventListener("input", () => this.syncFromRange())
  }

  // スライダー位置 0~1000 -> 秒
  positionToSeconds(pos) {
    const p = Math.max(0, Math.min(1000, pos))
    if (p <= 250) {
      return Math.round((p / 250) * 300)
    }
    if (p <= 750) {
      return Math.round(300 + ((p - 250) / 500) * (3600 - 300))
    }
    return Math.round(3600 + ((p - 750) / 250) * (7200 - 3600))
  }

  // 秒 -> スライダー位置 0~1000
  secondsToPosition(sec) {
    const s = Math.max(MIN_SEC, Math.min(MAX_SEC, sec))
    if (s <= 300) {
      return (s / 300) * 250
    }
    if (s <= 3600) {
      return 250 + ((s - 300) / (3600 - 300)) * (750 - 250)
    }
    return 750 + ((s - 3600) / (7200 - 3600)) * (1000 - 750)
  }

  syncFromHidden() {
    if (!this.hasHiddenInputTarget || !this.hasRangeInputTarget || !this.hasDisplayTarget) return
    const seconds = Math.max(MIN_SEC, Math.min(MAX_SEC, parseInt(this.hiddenInputTarget.value, 10) || MIN_SEC))
    this.hiddenInputTarget.value = seconds
    const pos = this.secondsToPosition(seconds)
    this.rangeInputTarget.value = Math.round(pos)
    this.displayTarget.textContent = this.formatHms(seconds)
  }

  syncFromRange() {
    if (!this.hasRangeInputTarget || !this.hasHiddenInputTarget || !this.hasDisplayTarget) return
    const pos = parseInt(this.rangeInputTarget.value, 10)
    const seconds = this.positionToSeconds(pos)
    this.hiddenInputTarget.value = seconds
    this.displayTarget.textContent = this.formatHms(seconds)
  }

  formatHms(totalSeconds) {
    const s = Math.max(0, Math.floor(totalSeconds))
    const hours = Math.floor(s / 3600)
    const minutes = Math.floor((s % 3600) / 60)
    const secs = s % 60
    const parts = []
    if (hours > 0) parts.push(`${hours}時間`)
    if (minutes > 0 || hours > 0) parts.push(`${minutes}分`)
    parts.push(`${secs}秒`)
    return parts.join("")
  }
}
