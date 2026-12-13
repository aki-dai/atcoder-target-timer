import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = [
    "container",
    "searchInput",
    "statusFilter",
    "countDisplay",
    "tableBody",
    "mobileBody",
    "desktopRowTemplate",
    "mobileRowTemplate",
    "cardGrid",
    "emptyMessage",
    "pagination",
    "importFileInput",
    "importError",
  ]

  static values = {
    itemsPerPage: { type: Number, default: 50 },
  }

  connect() {
    // 履歴スキーマ変更（message -> status）に伴い v2 に切り替える（互換性は考えない）
    this.historyKey = "att_history_v2"
    this.allHistory = []
    this.filteredHistory = []
    this.currentPage = 1
    this.searchQuery = ""
    this.statusFilter = ""

    this.loadHistory()
    this.render()

    // 他タブでlocalStorageが更新された場合に追従する
    this.boundHandleStorage = this.handleStorage.bind(this)
    window.addEventListener("storage", this.boundHandleStorage)
  }

  disconnect() {
    window.removeEventListener("storage", this.boundHandleStorage)
  }

  handleStorage(event) {
    if (!event) return
    if (event.key !== this.historyKey) return
    this.loadHistory()
    this.render()
  }

  loadHistory() {
    try {
      const raw = localStorage.getItem(this.historyKey)
      const parsed = raw ? JSON.parse(raw) : []
      this.allHistory = Array.isArray(parsed) ? parsed : []
    } catch {
      this.allHistory = []
    }
    this.updateStatusFilterOptions()
    this.applyFilter()
  }

  updateStatusFilterOptions() {
    if (!this.hasStatusFilterTarget) return

    // 既存のオプションをクリア（最初の「すべて」以外）
    const select = this.statusFilterTarget
    while (select.options.length > 1) {
      select.remove(1)
    }

    // ユニークなステータスを取得
    const statuses = new Set()
    this.allHistory.forEach((r) => {
      if (r && r.status) {
        const s = String(r.status).trim()
        if (s) {
          statuses.add(s)
        }
      }
    })

    // 定義順に並べる（未知の値は最後）
    const order = ["achieved", "solved", "retired"]
    const sortedStatuses = Array.from(statuses).sort((a, b) => {
      const ia = order.indexOf(a)
      const ib = order.indexOf(b)
      const ra = ia === -1 ? 999 : ia
      const rb = ib === -1 ? 999 : ib
      if (ra !== rb) return ra - rb
      return a.localeCompare(b)
    })

    sortedStatuses.forEach((s) => {
      const option = document.createElement("option")
      option.value = s
      option.textContent = this.statusLabel(s)
      select.appendChild(option)
    })
  }

  applyFilter() {
    let filtered = [...this.allHistory]

    // テキスト検索（コンテスト名・問題名のみ）
    if (this.searchQuery) {
      const query = this.searchQuery.toLowerCase()
      filtered = filtered.filter((r) => {
        if (!r) return false
        const contest = String(r.contest_screen_name || "").toLowerCase()
        const task = String(r.task_screen_name || "").toLowerCase()
        const taskName = String(r.task_name || "").toLowerCase()
        return contest.includes(query) || task.includes(query) || taskName.includes(query)
      })
    }

    // ステータス（status）フィルター
    if (this.statusFilter) {
      filtered = filtered.filter((r) => {
        if (!r) return false
        const status = String(r.status || "").trim()
        return status === this.statusFilter
      })
    }

    this.filteredHistory = filtered
    this.currentPage = 1
  }

  search() {
    if (!this.hasSearchInputTarget) return
    this.searchQuery = this.searchInputTarget.value.trim()
    this.applyFilter()
    this.render()
  }

  filterByStatus() {
    if (!this.hasStatusFilterTarget) return
    this.statusFilter = this.statusFilterTarget.value
    this.applyFilter()
    this.render()
  }

  render() {
    if (!this.hasContainerTarget) return

    const totalCount = this.filteredHistory.length
    const totalPages = Math.max(1, Math.ceil(totalCount / this.itemsPerPageValue))
    const startIndex = (this.currentPage - 1) * this.itemsPerPageValue
    const endIndex = startIndex + this.itemsPerPageValue
    const pageData = this.filteredHistory.slice(startIndex, endIndex)

    // 件数表示
    if (this.hasCountDisplayTarget) {
      this.countDisplayTarget.textContent = `全 ${totalCount} 件`
    }

    // 空メッセージ
    if (this.hasEmptyMessageTarget) {
      if (totalCount === 0) {
        this.emptyMessageTarget.classList.remove("hidden")
      } else {
        this.emptyMessageTarget.classList.add("hidden")
      }
    }

    // テーブル（md以上）
    if (this.hasTableBodyTarget) {
      if (totalCount === 0) {
        this.tableBodyTarget.replaceChildren()
      } else {
        this.renderTable(pageData)
      }
    }

    // テーブル（md以下）
    if (this.hasMobileBodyTarget) {
      if (totalCount === 0) {
        this.mobileBodyTarget.replaceChildren()
      } else {
        this.renderMobileTable(pageData)
      }
    }

    // カードグリッド（md以下）
    if (this.hasCardGridTarget) {
      if (totalCount === 0) {
        this.cardGridTarget.replaceChildren()
      } else {
        this.renderCardGrid(pageData)
      }
    }

    // ページネーション
    if (this.hasPaginationTarget) {
      this.renderPagination(totalPages)
    }
  }

  renderTable(data) {
    const tbody = this.tableBodyTarget
    tbody.replaceChildren()

    const dtf = new Intl.DateTimeFormat("ja-JP", {
      year: "numeric",
      month: "2-digit",
      day: "2-digit",
      hour: "2-digit",
      minute: "2-digit",
    })

    for (const r of data) {
      const fragment = this.desktopRowTemplateTarget.content.cloneNode(true)
      const row = fragment.querySelector("tr")

      const startedAt = r.started_at ? new Date(r.started_at) : null
      const startedText =
        startedAt && !Number.isNaN(startedAt.getTime()) ? dtf.format(startedAt) : "-"

      const contestText = String(r.contest_screen_name || "-")
      const assignmentText = String(r.assignment || "-")
      const taskNameText = String(r.task_name || "-")
      const topTaskLine = `${contestText} ${assignmentText}`.trim()

      const targetTimeText = this.formatSeconds(Number(r.target_time_sec ?? 0))
      const elapsedText = this.formatSeconds(Number(r.elapsed_sec ?? 0))

      // テンプレートから要素を取得して値を設定
      const startedEl = row.querySelector('[data-hist-field="startedText"]')
      const topTaskEl = row.querySelector('[data-hist-field="topTaskLine"]')
      const taskNameEl = row.querySelector('[data-hist-field="taskNameText"]')
      const ratingEl = row.querySelector('[data-hist-field="targetRatingText"]')
      const targetTimeEl = row.querySelector('[data-hist-field="targetTimeText"]')
      const elapsedEl = row.querySelector('[data-hist-field="elapsedText"]')
      const messageEl = row.querySelector('[data-hist-field="messageText"]')
      const btn = row.querySelector('[data-hist-field="setTargetButton"]')

      if (startedEl) startedEl.textContent = startedText
      if (topTaskEl) {
        topTaskEl.textContent = topTaskLine
        topTaskEl.title = topTaskLine
      }
      if (taskNameEl) {
        taskNameEl.textContent = taskNameText
        taskNameEl.title = taskNameText
      }
      if (ratingEl) ratingEl.textContent = String(r.target_rating ?? "-")
      if (targetTimeEl) {
        targetTimeEl.textContent = `目標 ${targetTimeText}`
        targetTimeEl.title = targetTimeText
      }
      if (elapsedEl) {
        elapsedEl.textContent = `解答 ${elapsedText}`
        elapsedEl.title = elapsedText
      }
      if (messageEl) messageEl.textContent = this.statusLabel(String(r.status || ""))
      if (btn) {
        btn.dataset.historyRecord = JSON.stringify(r)
      }

      tbody.appendChild(row)
    }
  }

  renderMobileTable(data) {
    const tbody = this.mobileBodyTarget
    tbody.replaceChildren()

    const dtf = new Intl.DateTimeFormat("ja-JP", {
      year: "numeric",
      month: "2-digit",
      day: "2-digit",
      hour: "2-digit",
      minute: "2-digit",
    })

    for (const r of data) {
      const fragment = this.mobileRowTemplateTarget.content.cloneNode(true)
      const row = fragment.querySelector("tr")

      const startedAt = r.started_at ? new Date(r.started_at) : null
      const startedText =
        startedAt && !Number.isNaN(startedAt.getTime()) ? dtf.format(startedAt) : "-"

      const contestText = String(r.contest_screen_name || "-")
      const assignmentText = String(r.assignment || "-")
      const taskNameText = String(r.task_name || "-")
      const topTaskLine = `${contestText} ${assignmentText}`.trim()

      const targetRatingText = String(r.target_rating ?? "-")
      const targetTimeText = this.formatSeconds(Number(r.target_time_sec ?? 0))
      const elapsedText = this.formatSeconds(Number(r.elapsed_sec ?? 0))
      const messageText = this.statusLabel(String(r.status || ""))

      // テンプレートから要素を取得して値を設定
      const startedEl = row.querySelector('[data-hist-field="startedText"]')
      const topTaskEl = row.querySelector('[data-hist-field="topTaskLine"]')
      const taskNameEl = row.querySelector('[data-hist-field="taskNameText"]')
      const ratingEl = row.querySelector('[data-hist-field="targetRatingText"]')
      const targetTimeEl = row.querySelector('[data-hist-field="targetTimeText"]')
      const elapsedEl = row.querySelector('[data-hist-field="elapsedText"]')
      const messageEl = row.querySelector('[data-hist-field="messageText"]')
      const btn = row.querySelector('[data-hist-field="setTargetButton"]')

      if (startedEl) startedEl.textContent = startedText
      if (topTaskEl) topTaskEl.textContent = topTaskLine
      if (taskNameEl) taskNameEl.textContent = taskNameText
      if (ratingEl) ratingEl.textContent = targetRatingText
      if (targetTimeEl) targetTimeEl.textContent = `目標 ${targetTimeText}`
      if (elapsedEl) elapsedEl.textContent = `解答 ${elapsedText}`
      if (messageEl) messageEl.textContent = messageText
      if (btn) {
        btn.dataset.historyRecord = JSON.stringify(r)
      }

      tbody.appendChild(row)
    }
  }

  renderPagination(totalPages) {
    const pagination = this.paginationTarget
    pagination.replaceChildren()

    if (totalPages <= 1) return

    const prevButton = document.createElement("button")
    prevButton.type = "button"
    prevButton.className =
      "px-3 py-1 text-sm font-medium text-slate-700 bg-white border border-slate-300 rounded-l-md hover:bg-slate-50 disabled:opacity-50 disabled:cursor-not-allowed"
    prevButton.textContent = "前へ"
    prevButton.disabled = this.currentPage === 1
    prevButton.addEventListener("click", () => {
      if (this.currentPage > 1) {
        this.currentPage--
        this.render()
        this.scrollToTop()
      }
    })
    pagination.appendChild(prevButton)

    const pageInfo = document.createElement("span")
    pageInfo.className = "px-4 py-1 text-sm text-slate-700"
    pageInfo.textContent = `${this.currentPage} / ${totalPages}`
    pagination.appendChild(pageInfo)

    const nextButton = document.createElement("button")
    nextButton.type = "button"
    nextButton.className =
      "px-3 py-1 text-sm font-medium text-slate-700 bg-white border border-slate-300 rounded-r-md hover:bg-slate-50 disabled:opacity-50 disabled:cursor-not-allowed"
    nextButton.textContent = "次へ"
    nextButton.disabled = this.currentPage === totalPages
    nextButton.addEventListener("click", () => {
      if (this.currentPage < totalPages) {
        this.currentPage++
        this.render()
        this.scrollToTop()
      }
    })
    pagination.appendChild(nextButton)
  }

  scrollToTop() {
    if (this.hasContainerTarget) {
      this.containerTarget.scrollIntoView({ behavior: "smooth", block: "start" })
    }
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

  escapeHtml(text) {
    const div = document.createElement("div")
    div.textContent = text
    return div.innerHTML
  }

  exportCsv() {
    try {
      const history = this.allHistory
      if (history.length === 0) {
        alert("エクスポートする履歴がありません。")
        return
      }

      // CSVヘッダー
      const headers = [
        "contest_screen_name",
        "task_screen_name",
        "task_name",
        "assignment",
        "target_rating",
        "target_time_sec",
        "elapsed_sec",
        "started_at",
        "finished_at",
        "status",
      ]

      // CSV行を生成
      const rows = [headers.join(",")]

      for (const r of history) {
        const values = [
          this.csvEscape(String(r.contest_screen_name || "")),
          this.csvEscape(String(r.task_screen_name || "")),
          this.csvEscape(String(r.task_name || "")),
          this.csvEscape(String(r.assignment || "")),
          String(r.target_rating ?? ""),
          String(r.target_time_sec ?? ""),
          String(r.elapsed_sec ?? ""),
          this.csvEscape(String(r.started_at || "")),
          this.csvEscape(String(r.finished_at || "")),
          this.csvEscape(String(r.status || "")),
        ]
        rows.push(values.join(","))
      }

      const csvContent = rows.join("\n")
      const blob = new Blob(["\uFEFF" + csvContent], { type: "text/csv;charset=utf-8;" })
      const url = URL.createObjectURL(blob)
      const link = document.createElement("a")
      link.href = url
      link.download = `atcoder_target_timer_history_${new Date().toISOString().split("T")[0]}.csv`
      document.body.appendChild(link)
      link.click()
      document.body.removeChild(link)
      URL.revokeObjectURL(url)
    } catch (e) {
      console.error("CSV export failed", e)
      alert("CSVのエクスポートに失敗しました。")
    }
  }

  csvEscape(value) {
    if (value.includes(",") || value.includes('"') || value.includes("\n")) {
      return `"${value.replace(/"/g, '""')}"`
    }
    return value
  }

  importCsv() {
    if (!this.hasImportFileInputTarget) return

    const file = this.importFileInputTarget.files[0]
    if (!file) {
      alert("ファイルを選択してください。")
      return
    }

    const reader = new FileReader()
    reader.onload = (e) => {
      try {
        const text = e.target.result
        const lines = text.split(/\r?\n/).filter((line) => line.trim())

        if (lines.length === 0) {
          this.showImportError("CSVファイルが空です。")
          return
        }

        // ヘッダー検証
        const headerLine = lines[0].replace(/^\uFEFF/, "") // BOM除去
        const headers = this.parseCsvLine(headerLine)
        const requiredHeaders = [
          "contest_screen_name",
          "task_screen_name",
          "task_name",
          "assignment",
          "target_rating",
          "target_time_sec",
          "elapsed_sec",
          "started_at",
          "finished_at",
          "status",
        ]

        const missingHeaders = requiredHeaders.filter((h) => !headers.includes(h))
        if (missingHeaders.length > 0) {
          this.showImportError(
            `必須の列が不足しています: ${missingHeaders.join(", ")}\n\n必要な列: ${requiredHeaders.join(", ")}`
          )
          return
        }

        // データ行をパース
        const imported = []
        for (let i = 1; i < lines.length; i++) {
          const values = this.parseCsvLine(lines[i])
          if (values.length === 0) continue

          const record = {}
          headers.forEach((header, idx) => {
            const value = values[idx] || ""
            if (["target_rating", "target_time_sec", "elapsed_sec"].includes(header)) {
              record[header] = value === "" ? 0 : Number(value) || 0
            } else {
              record[header] = value
            }
          })
          imported.push(record)
        }

        if (imported.length === 0) {
          this.showImportError("インポートできるデータがありません。")
          return
        }

        // 確認ダイアログ
        const currentCount = this.allHistory.length
        const message = `現在の履歴（${currentCount}件）は全て削除され、CSVの内容（${imported.length}件）で上書きされます。\n\nこの操作は元に戻せません。\n\nインポート前にエクスポートしてバックアップすることをお勧めします。\n\n本当にインポートしますか？`

        if (!window.confirm(message)) {
          return
        }

        // インポート実行
        localStorage.setItem(this.historyKey, JSON.stringify(imported))
        this.loadHistory()
        this.render()

        // ファイル入力をリセット
        this.importFileInputTarget.value = ""
        this.hideImportError()

        alert(`インポートが完了しました。（${imported.length}件）`)
      } catch (e) {
        console.error("CSV import failed", e)
        this.showImportError(`CSVのインポートに失敗しました: ${e.message}`)
      }
    }

    reader.onerror = () => {
      this.showImportError("ファイルの読み込みに失敗しました。")
    }

    reader.readAsText(file, "UTF-8")
  }

  parseCsvLine(line) {
    const values = []
    let current = ""
    let inQuotes = false

    for (let i = 0; i < line.length; i++) {
      const char = line[i]

      if (char === '"') {
        if (inQuotes && line[i + 1] === '"') {
          current += '"'
          i++
        } else {
          inQuotes = !inQuotes
        }
      } else if (char === "," && !inQuotes) {
        values.push(current)
        current = ""
      } else {
        current += char
      }
    }
    values.push(current)

    return values
  }

  showImportError(message) {
    if (this.hasImportErrorTarget) {
      this.importErrorTarget.textContent = message
      this.importErrorTarget.classList.remove("hidden")
    } else {
      alert(message)
    }
  }

  hideImportError() {
    if (this.hasImportErrorTarget) {
      this.importErrorTarget.classList.add("hidden")
      this.importErrorTarget.textContent = ""
    }
  }

  setTarget(event) {
    try {
      const button = event.currentTarget
      const recordJson = button.dataset.historyRecord
      if (!recordJson) return

      const record = JSON.parse(recordJson)
      const taskScreenName = String(record.task_screen_name || "").trim()
      const targetRating = Number(record.target_rating) || 0

      if (!taskScreenName) {
        alert("問題名が取得できませんでした。")
        return
      }

      // timer-permalink_controller がURLパラメータから自動入力してくれるので、
      // task_name / rating を付けてタイマーページへ遷移する
      const url = new URL(window.location.origin + "/")
      url.searchParams.set("task_name", taskScreenName)
      url.searchParams.set("rating", String(targetRating))
      window.location.href = url.toString()
    } catch (e) {
      console.error("setTarget failed", e)
      alert("目標設定に失敗しました。")
    }
  }

  statusLabel(status) {
    if (status === "achieved") return "目標達成!"
    if (status === "solved") return "AC"
    if (status === "retired") return "リタイア"
    return "-"
  }
}

