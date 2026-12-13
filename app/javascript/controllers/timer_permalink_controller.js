import { Controller } from "@hotwired/stimulus"

// トップページのURLパラメータからフォームを自動入力してタイマー表示まで行う。
// また、タイマー表示（フォーム送信）時にURLへ task_name / rating を自動付与する。
// さらに、task_name / rating を sessionStorage に保存し、URLに無い場合は復元する。
//
// 想定URL:
// - /?task_name=abc123_a&rating=1200
// 互換:
// - task_screen_name / target_rating も受け付ける
export default class extends Controller {
  static targets = ["contestSelect", "taskSelect", "targetRating"]

  connect() {
    this.applyParamsAndAutoSubmit()
  }

  applyParamsAndAutoSubmit() {
    const url = new URL(window.location.href)
    const urlTaskName =
      url.searchParams.get("task_name") ||
      url.searchParams.get("task_screen_name") ||
      ""
    const urlRatingRaw =
      url.searchParams.get("rating") ||
      url.searchParams.get("target_rating") ||
      ""

    const hasUrlAny = Boolean(urlTaskName || urlRatingRaw)

    // URLに値がある場合は、それを sessionStorage に保存する（片方だけでも保存する）
    if (hasUrlAny) {
      if (urlTaskName) {
        this.setSessionItem("task_name", urlTaskName)
      }
      const normalizedUrlRating = this.normalizeRating(urlRatingRaw)
      if (normalizedUrlRating !== null) {
        this.setSessionItem("rating", String(normalizedUrlRating))
      }
    }

    // URLに task_name/rating が無い場合は、sessionStorage を参照して復元する
    const taskName = hasUrlAny ? urlTaskName : this.getSessionItem("task_name") || ""
    const ratingRaw = hasUrlAny ? urlRatingRaw : this.getSessionItem("rating") || ""

    if (!taskName && !ratingRaw) return

    const rating = this.normalizeRating(ratingRaw)
    if (rating !== null) {
      this.targetRatingTarget.value = String(rating)
    }

    const opt = this.findTaskOption(taskName)
    if (opt) {
      const contestId = opt.dataset.contestId || ""
      if (contestId) {
        this.contestSelectTarget.value = contestId
        // contest-task-selector の絞り込みを発火
        this.contestSelectTarget.dispatchEvent(new Event("change", { bubbles: true }))
      }
      this.taskSelectTarget.value = opt.value
    }

    // task_name と rating が揃っていて、選択肢が見つかったら自動送信
    if (opt && rating !== null) {
      this.element.requestSubmit()
    }
  }

  // turbo:submit-end で呼ばれる（送信後にURLへパラメータを同期）
  syncUrl(event) {
    // 失敗時はURLを汚さない（ネットワークエラーなど）
    if (event?.detail && event.detail.success === false) return

    const selected = this.taskSelectTarget.selectedOptions?.[0]
    const taskScreenName = selected?.dataset?.taskScreenName || ""
    const rating = this.normalizeRating(this.targetRatingTarget.value)
    if (!taskScreenName || rating === null) return

    // タイマーを開いた（表示した）時点の値を sessionStorage に保存する
    this.setSessionItem("task_name", taskScreenName)
    this.setSessionItem("rating", String(rating))

    const url = new URL(window.location.href)
    url.searchParams.set("task_name", taskScreenName)
    url.searchParams.set("rating", String(rating))

    // 内部パラメータが残っていたら消して、共有URLをシンプルにする
    url.searchParams.delete("contest_id")
    url.searchParams.delete("contest_task_id")
    url.searchParams.delete("target_rating")
    url.searchParams.delete("task_screen_name")

    window.history.replaceState({}, "", url)
  }

  findTaskOption(taskName) {
    const options = Array.from(this.taskSelectTarget.options || [])
    return (
      options.find((o) => o.dataset?.taskScreenName === taskName) ||
      options.find((o) => o.dataset?.taskName === taskName) ||
      null
    )
  }

  normalizeRating(raw) {
    const n = Number(String(raw).trim())
    if (!Number.isFinite(n)) return null
    const clamped = Math.max(0, Math.min(5000, Math.round(n)))
    return clamped
  }

  getSessionItem(key) {
    try {
      return window.sessionStorage.getItem(key)
    } catch {
      return null
    }
  }

  setSessionItem(key, value) {
    try {
      window.sessionStorage.setItem(key, value)
    } catch {
      // sessionStorage が使えない環境でも動作は継続する
    }
  }
}



