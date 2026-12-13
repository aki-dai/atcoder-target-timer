import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = [
    "remaining",
    "elapsed",
    "result",
    "primaryButton",
    "resetButton",
    "solvedButton",
    "retireButton",
    "modeLabel",
    "targetHint",
    "pauseState",
    "history",
    "historyEmpty",
  ]

  static values = {
    targetTime: Number,
    a: Number,
    b: Number,
    c: Number,
    k: Number,
    contestScreenName: String,
    taskScreenName: String,
    taskName: String,
    assignment: String,
    targetRating: Number,
  }

  connect() {
    // 目標時間に応じて上限を設定（少なくとも目標時間までは計測可能にする）
    // 絶対上限は 99:59:59（= 359,999秒）とする
    const targetTimeSec = Number(this.targetTimeValue) || 7200
    this.maxSeconds = Math.max(7200, Math.min(359999, targetTimeSec * 1.5))
    // 履歴スキーマ変更（message -> status）に伴い v2 に切り替える（互換性は考えない）
    this.historyKey = "att_history_v2"
    this.intervalId = null
    this.running = false
    this.finished = false
    this.hasStarted = false
    this.accumulatedMs = 0
    this.startedAtMs = null
    this.startedAtEpochMs = null

    // ページ遷移時の確認ダイアログ用のイベントハンドラを設定
    this.beforeUnloadHandler = (event) => {
      if (this.running) {
        event.preventDefault()
        event.returnValue = ""
        return ""
      }
    }
    this.turboBeforeVisitHandler = (event) => {
      if (this.running) {
        const ok = window.confirm("ページを移動するとタイマーがリセットされます。このページを離れますか？")
        if (!ok) {
          event.preventDefault()
        }
      }
    }
    window.addEventListener("beforeunload", this.beforeUnloadHandler)
    document.addEventListener("turbo:before-visit", this.turboBeforeVisitHandler)

    this.render()
    this.updateUiState()
    this.renderHistory()
  }

  disconnect() {
    this.stopInterval()
    // イベントリスナーを削除
    if (this.beforeUnloadHandler) {
      window.removeEventListener("beforeunload", this.beforeUnloadHandler)
    }
    if (this.turboBeforeVisitHandler) {
      document.removeEventListener("turbo:before-visit", this.turboBeforeVisitHandler)
    }
  }

  togglePrimary() {
    if (this.finished) return

    if (!this.hasStarted) {
      this.startInternal()
      return
    }

    if (this.running) {
      this.pauseInternal()
      return
    }

    this.resumeInternal()
  }

  startInternal() {
    if (this.finished) return
    if (this.running) return

    this.running = true
    this.hasStarted = true
    this.solvedButtonTarget.disabled = false
    if (this.hasRetireButtonTarget) {
      this.retireButtonTarget.disabled = false
    }
    if (!this.startedAtEpochMs) {
      this.startedAtEpochMs = Date.now()
    }
    this.startedAtMs = performance.now()

    this.updateUiState()
    this.startInterval()
  }

  pauseInternal() {
    if (this.finished) return
    if (!this.running) return

    this.accumulatedMs = this.currentElapsedMs()
    this.running = false
    this.startedAtMs = null
    this.updateUiState()
    this.stopInterval()
    this.render()
  }

  resumeInternal() {
    if (this.finished) return
    if (this.running) return
    if (!this.hasStarted) return

    this.running = true
    this.startedAtMs = performance.now()
    this.updateUiState()
    this.startInterval()
  }

  reset() {
    const shouldConfirm = this.hasStarted || this.running || this.finished || this.accumulatedMs > 0
    if (shouldConfirm) {
      const ok = window.confirm("リセットしますか？計測結果も消えます。")
      if (!ok) return
    }

    this.stopInterval()

    this.running = false
    this.finished = false
    this.hasStarted = false
    this.accumulatedMs = 0
    this.startedAtMs = null
    this.startedAtEpochMs = null

    this.solvedButtonTarget.disabled = true

    this.resultTarget.textContent = "未計測"

    this.updateUiState()
    this.render()
  }

  solved() {
    if (this.finished) return
    if (!this.hasStarted) return

    const elapsedSeconds = this.currentElapsedMs() / 1000
    const status = elapsedSeconds <= Number(this.targetTimeValue) ? "achieved" : "solved"
    this.finish(status, elapsedSeconds)
  }

  retire() {
    if (this.finished) return
    if (!this.hasStarted) return

    const ok = window.confirm("リタイアしますか？")
    if (!ok) return

    const elapsedSeconds = this.currentElapsedMs() / 1000
    this.finish("retired", elapsedSeconds)
  }

  startInterval() {
    this.stopInterval()
    this.intervalId = window.setInterval(() => this.tick(), 200)
  }

  stopInterval() {
    if (this.intervalId) {
      window.clearInterval(this.intervalId)
      this.intervalId = null
    }
  }

  tick() {
    const elapsedSeconds = this.currentElapsedMs() / 1000
    if (elapsedSeconds >= this.maxSeconds) {
      // ステータスは3種類のみなので、タイムオーバーは retired 扱いにする
      this.finish("retired", elapsedSeconds)
      return
    }
    this.render()
  }

  finish(status, elapsedSeconds) {
    this.stopInterval()
    this.running = false
    this.finished = true
    this.accumulatedMs = Math.min(elapsedSeconds * 1000, this.maxSeconds * 1000)
    this.startedAtMs = null

    this.solvedButtonTarget.disabled = true
    if (this.hasRetireButtonTarget) {
      this.retireButtonTarget.disabled = true
    }

    const elapsedText = this.formatSeconds(elapsedSeconds)
    const ratingText = this.equivalentRatingText(elapsedSeconds)
    const message = this.statusLabel(status)
    this.resultTarget.textContent = `${message} 解答時間: ${elapsedText}（相当レーティング: ${ratingText}）`
    this.saveHistory(status, elapsedSeconds)
    this.updateUiState()
    this.render()
    this.renderHistory()
  }

  currentElapsedMs() {
    if (!this.running) {
      return this.accumulatedMs
    }
    return this.accumulatedMs + (performance.now() - this.startedAtMs)
  }

  render() {
    const elapsedSeconds = this.currentElapsedMs() / 1000
    const remainingSeconds = this.targetTimeValue - elapsedSeconds

    this.elapsedTarget.textContent = this.formatSeconds(elapsedSeconds)
    this.remainingTarget.textContent = this.formatSeconds(remainingSeconds)

    if (remainingSeconds < 0) {
      this.remainingTarget.classList.add("text-yellow-300")
    } else {
      this.remainingTarget.classList.remove("text-yellow-300")
    }
  }

  updateUiState() {
    if (this.hasModeLabelTarget) {
      this.modeLabelTarget.textContent = this.hasStarted ? "残り" : "目標時間"
    }

    if (this.hasTargetHintTarget) {
      if (this.hasStarted) {
        this.targetHintTarget.classList.remove("hidden")
      } else {
        this.targetHintTarget.classList.add("hidden")
      }
    }

    if (this.hasPauseStateTarget) {
      const show = this.hasStarted && !this.finished && !this.running
      if (show) {
        this.pauseStateTarget.classList.remove("hidden")
        this.pauseStateTarget.classList.add("inline-flex")
        this.pauseStateTarget.textContent = "一時停止中"
      } else {
        this.pauseStateTarget.classList.add("hidden")
        this.pauseStateTarget.classList.remove("inline-flex")
      }
    }

    if (this.hasSolvedButtonTarget) {
      this.solvedButtonTarget.disabled = !this.hasStarted || this.finished
    }
    if (this.hasRetireButtonTarget) {
      this.retireButtonTarget.disabled = !this.hasStarted || this.finished
    }

    this.updatePrimaryButton()
  }

  updatePrimaryButton() {
    if (!this.hasPrimaryButtonTarget) return

    const startClass = this.primaryButtonTarget.dataset.timerPrimaryStartClass
    const resumeClass = this.primaryButtonTarget.dataset.timerPrimaryResumeClass
    const pauseClass = this.primaryButtonTarget.dataset.timerPrimaryPauseClass
    if (!startClass || !resumeClass || !pauseClass) return

    if (this.finished) {
      this.primaryButtonTarget.disabled = true
      this.primaryButtonTarget.textContent = "終了"
      this.primaryButtonTarget.className = pauseClass
      return
    }

    if (!this.hasStarted) {
      this.primaryButtonTarget.disabled = false
      this.primaryButtonTarget.textContent = "スタート"
      this.primaryButtonTarget.className = startClass
      return
    }

    if (this.running) {
      this.primaryButtonTarget.disabled = false
      this.primaryButtonTarget.textContent = "一時停止"
      this.primaryButtonTarget.className = pauseClass
      return
    }

    this.primaryButtonTarget.disabled = false
    this.primaryButtonTarget.textContent = "再開"
    this.primaryButtonTarget.className = resumeClass
  }

  saveHistory(status, elapsedSeconds) {
    try {
      if (!this.contestScreenNameValue || !this.taskScreenNameValue) return

      const startedAtMs = this.startedAtEpochMs || Date.now()
      const record = {
        contest_screen_name: this.contestScreenNameValue,
        task_screen_name: this.taskScreenNameValue,
        task_name: this.taskNameValue || "",
        assignment: this.assignmentValue || "",
        target_rating: Number(this.targetRatingValue) || 0,
        target_time_sec: Number(this.targetTimeValue) || 0,
        elapsed_sec: Number.isFinite(elapsedSeconds) ? elapsedSeconds : 0,
        started_at: new Date(startedAtMs).toISOString(),
        finished_at: new Date().toISOString(),
        status: String(status || ""),
      }

      const list = this.loadAllHistory()
      list.unshift(record)
      localStorage.setItem(this.historyKey, JSON.stringify(list))
      // 履歴更新イベントを発火
      window.dispatchEvent(new CustomEvent("history:updated"))
    } catch (e) {
      console.error("saveHistory failed", e)
    }
  }

  loadAllHistory() {
    try {
      const raw = localStorage.getItem(this.historyKey)
      const parsed = raw ? JSON.parse(raw) : []
      return Array.isArray(parsed) ? parsed : []
    } catch {
      return []
    }
  }

  renderHistory() {
    if (!this.hasHistoryTarget || !this.hasHistoryEmptyTarget) return
    if (!this.contestScreenNameValue || !this.taskScreenNameValue) return

    const list = this
      .loadAllHistory()
      .filter(
        (r) =>
          r &&
          r.contest_screen_name === this.contestScreenNameValue &&
          r.task_screen_name === this.taskScreenNameValue
      )
      .slice(0, 20)

    if (list.length === 0) {
      this.historyEmptyTarget.classList.remove("hidden")
      this.historyTarget.classList.add("hidden")
      this.historyTarget.innerHTML = ""
      return
    }

    this.historyEmptyTarget.classList.add("hidden")
    this.historyTarget.classList.remove("hidden")

    const container = document.createElement("div")
    container.className = "border-t border-slate-200"

    const header = document.createElement("div")
    header.className =
      "grid grid-cols-2 sm:grid-cols-5 gap-2 px-4 sm:px-5 py-3 text-xs font-semibold text-slate-600 bg-slate-50"
    header.appendChild(this.textCell("日時"))
    header.appendChild(this.textCell("目標R"))
    header.appendChild(this.textCell("目標時間"))
    header.appendChild(this.textCell("解答時間"))
    header.appendChild(this.textCell(""))
    container.appendChild(header)

    const dtf = new Intl.DateTimeFormat("ja-JP", {
      year: "numeric",
      month: "2-digit",
      day: "2-digit",
      hour: "2-digit",
      minute: "2-digit",
    })

    for (const r of list) {
      const row = document.createElement("div")
      row.className =
        "grid grid-cols-2 sm:grid-cols-5 gap-2 px-4 sm:px-5 py-3 text-sm text-slate-800 border-t border-slate-200"

      const startedAt = r.started_at ? new Date(r.started_at) : null
      const startedText = startedAt && !Number.isNaN(startedAt.getTime()) ? dtf.format(startedAt) : "-"
      row.appendChild(this.textCell(startedText))
      row.appendChild(this.textCell(String(r.target_rating ?? "-")))
      row.appendChild(this.textCell(this.formatSeconds(Number(r.target_time_sec ?? 0))))
      row.appendChild(this.textCell(this.formatSeconds(Number(r.elapsed_sec ?? 0))))
      row.appendChild(this.textCell(this.statusLabel(String(r.status || ""))))
      container.appendChild(row)
    }

    this.historyTarget.replaceChildren(container)
  }

  textCell(text) {
    const div = document.createElement("div")
    div.className = "tabular-nums"
    div.textContent = text
    return div
  }

  formatSeconds(totalSeconds) {
    const sign = totalSeconds < 0 ? "-" : ""
    const s = Math.abs(Math.floor(totalSeconds))

    const hours = Math.floor(s / 3600)
    const minutes = Math.floor((s % 3600) / 60)
    const seconds = s % 60

    const ss = String(seconds).padStart(2, "0")
    if (hours > 0) {
      return `${sign}${hours}:${String(minutes).padStart(2, "0")}:${ss}`
    }
    return `${sign}${String(minutes).padStart(2, "0")}:${ss}`
  }

  equivalentRatingText(timeSeconds) {
    const a = Number(this.aValue)
    const b = Number(this.bValue)
    const c = Number(this.cValue)
    const k = Number(this.kValue)

    if (!Number.isFinite(a) || !Number.isFinite(b) || !Number.isFinite(c) || !Number.isFinite(k)) {
      return "-"
    }
    if (a < 0) return "-"
    if (k === 0) return "-"

    const t = Number(timeSeconds)
    if (!Number.isFinite(t)) return "-"

    // 解析的に逆関数が書けないので、r を数値的に解く（単調減少を仮定）
    // f(r) = a*exp(k*r) + b*r + c - t
    const f = (r) => a * Math.exp(k * r) + b * r + c - t

    let lo = 0
    let hi = 5000
    let flo = f(lo)
    let fhi = f(hi)

    // 端点で符号が同じなら、解が範囲外 or 単調性が崩れている可能性があるので近い側を返す
    if (!Number.isFinite(flo) || !Number.isFinite(fhi)) return "-"
    if (flo === 0) return "0"
    if (fhi === 0) return "5000"
    if (flo * fhi > 0) {
      return Math.abs(flo) < Math.abs(fhi) ? "0" : "5000"
    }

    for (let i = 0; i < 60; i++) {
      const mid = (lo + hi) / 2
      const fmid = f(mid)
      if (!Number.isFinite(fmid)) break
      if (fmid === 0) {
        lo = hi = mid
        break
      }
      if (flo * fmid <= 0) {
        hi = mid
        fhi = fmid
      } else {
        lo = mid
        flo = fmid
      }
    }

    const r = (lo + hi) / 2
    if (!Number.isFinite(r)) return "-"

    const clamped = Math.max(0, Math.min(5000, r))
    return String(Math.round(clamped))
  }

  statusLabel(status) {
    if (status === "achieved") return "目標達成!"
    if (status === "solved") return "AC"
    if (status === "retired") return "リタイア"
    return "-"
  }
}


