import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["button", "panel"]

  connect() {
    // まず全てのパネルを非表示にする
    this.panelTargets.forEach((panel) => {
      panel.classList.add("hidden")
    })

    // URLパラメータからタブを取得、またはデフォルトで「estimation-algorithm」を表示
    const url = new URL(window.location.href)
    const tabParam = url.searchParams.get("tab")
    const defaultTab = "estimation-algorithm"
    const activeTab = tabParam || defaultTab

    this.showTab(activeTab)
  }

  show(event) {
    event.preventDefault()
    const tabId = event.currentTarget.dataset.tabId
    this.showTab(tabId)
    
    // URLパラメータを更新（ブラウザ履歴に追加しない）
    const url = new URL(window.location.href)
    url.searchParams.set("tab", tabId)
    window.history.replaceState({}, "", url)
  }

  showTab(tabId) {
    const availableTabIds = this.panelTargets.map((panel) => panel.dataset.tabId)
    const activeTabId = availableTabIds.includes(tabId) ? tabId : availableTabIds[0]

    // すべてのタブボタンとパネルを非アクティブにする
    this.buttonTargets.forEach((button) => {
      const isActive = button.dataset.tabId === activeTabId
      if (isActive) {
        button.classList.add("bg-blue-600", "text-white")
        button.classList.remove("bg-white", "text-slate-700", "ring-1", "ring-slate-200", "hover:bg-slate-50")
      } else {
        button.classList.remove("bg-blue-600", "text-white")
        button.classList.add("bg-white", "text-slate-700", "ring-1", "ring-slate-200", "hover:bg-slate-50")
      }
    })

    // すべてのパネルを非表示にする
    this.panelTargets.forEach((panel) => {
      const isActive = panel.dataset.tabId === activeTabId
      if (isActive) {
        panel.classList.remove("hidden")
        panel.hidden = false
      } else {
        panel.classList.add("hidden")
        panel.hidden = true
      }
    })
  }
}
