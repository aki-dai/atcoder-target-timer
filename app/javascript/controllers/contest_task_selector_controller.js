import { Controller } from "@hotwired/stimulus"

// コンテスト選択に応じて、問題セलेकタを絞り込む
export default class extends Controller {
  static targets = ["contestSelect", "taskSelect"]

  connect() {
    this.filterTasks()
  }

  contestChanged() {
    this.filterTasks()
  }

  filterTasks() {
    const contestId = this.contestSelectTarget.value
    const taskSelect = this.taskSelectTarget

    const options = Array.from(taskSelect.options)
    const placeholder = options[0]

    let firstVisibleValue = ""
    for (const opt of options) {
      if (opt === placeholder) {
        opt.hidden = false
        continue
      }

      const optContestId = opt.dataset.contestId
      const visible = contestId === "" || optContestId === contestId
      opt.hidden = !visible

      if (visible && !opt.disabled && firstVisibleValue === "") {
        firstVisibleValue = opt.value
      }
    }

    if (contestId === "") {
      return
    }

    const currentSelected = taskSelect.value
    const selectedOption = options.find((o) => o.value === currentSelected)
    const selectedIsVisible = selectedOption && !selectedOption.hidden
    const selectedIsEnabled = selectedOption && !selectedOption.disabled

    if (!selectedIsVisible || !selectedIsEnabled) {
      taskSelect.value = firstVisibleValue || ""
    }
  }
}


