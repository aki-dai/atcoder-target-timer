import { Controller } from "@hotwired/stimulus"
import Chart from "chart.js/auto"

// standing_solve_time_median_bins（棒） + target_time_parameter（指数曲線）の複合グラフをChart.jsで描画する
export default class extends Controller {
  static targets = ["canvas", "status", "formula"]

  static values = {
    url: String,
    targetRating: Number,
    targetTime: Number,
  }

  connect() {
    this.chart = null
    this.bins = []
    // Stimulus Controllerにはdata（DataMap）が存在するため、別名を使う
    this.detailsData = null
    this.loading = false
    this.renderToken = 0

    this.handleToggle = this.handleToggle.bind(this)
    this.element.addEventListener("toggle", this.handleToggle)

    // 既に開いている状態で接続された場合は描画する
    if (this.element.open) {
      this.load()
    }
  }

  disconnect() {
    this.element.removeEventListener("toggle", this.handleToggle)
    this.destroyChart()
  }

  handleToggle() {
    if (this.element.open) {
      if (this.detailsData) {
        this.queueRender(this.detailsData)
      } else {
        this.load()
      }
      return
    }

    // 閉じたらChart.jsのResizeObserver等を止めるため破棄する
    this.destroyChart()
  }

  async load() {
    if (!this.hasUrlValue) return
    if (!this.element.open) return
    if (this.loading) return
    this.loading = true

    if (this.hasStatusTarget) {
      this.statusTarget.textContent = "読み込み中..."
    }
    if (this.hasFormulaTarget) {
      this.formulaTarget.textContent = ""
    }

    try {
      const res = await fetch(this.urlValue, { headers: { Accept: "application/json" } })
      if (!res.ok) throw new Error(`HTTP ${res.status}`)
      const data = await res.json()
      this.detailsData = data
      if (this.element.open) {
        this.queueRender(data)
      }
      if (this.hasStatusTarget) {
        this.statusTarget.textContent = ""
      }
    } catch (e) {
      console.error(e)
      if (this.hasStatusTarget) {
        this.statusTarget.textContent = "グラフを表示できませんでした。"
      }
      if (this.hasFormulaTarget) {
        this.formulaTarget.textContent = "（取得に失敗しました）"
      }
    } finally {
      this.loading = false
    }
  }

  renderChart(data) {
    if (!this.hasCanvasTarget) return
    if (!this.element.open) return
    this.destroyChart()

    // 6000秒以下のみ表示（念のためクライアント側でもフィルタ）
    const bins = (Array.isArray(data?.bins) ? data.bins : []).filter(
      (b) => Number(b?.solve_time_median) <= 6000
    )
    this.bins = bins
    const param = data?.target_time_parameter

    const a = Number(param?.a)
    const b = Number(param?.b)
    const c = Number(param?.c)
    const k = Number(param?.k)
    const hasCurve =
      Number.isFinite(a) &&
      Number.isFinite(b) &&
      Number.isFinite(c) &&
      Number.isFinite(k) &&
      a >= 0

    this.renderFormula({ a, b, c, k, hasCurve })

    const tr = Number(this.targetRatingValue || 0)
    const tt = Number(this.targetTimeValue || 0)

    const clampedTr = Number.isFinite(tr) ? Math.max(0, Math.min(2800, tr)) : 0
    const xMin = Math.max(0, clampedTr - 800)
    const xMax = Math.min(3200, clampedTr + 800)

    const barData = bins
      .map((b) => ({ x: Number(b.least_rating), y: Number(b.solve_time_median) }))
      .filter((p) => Number.isFinite(p.x) && Number.isFinite(p.y) && p.x >= xMin && p.x <= xMax)

    const curveData = []
    if (hasCurve) {
      for (let r = xMin; r <= xMax; r += 20) {
        const t = a * Math.exp(k * r) + b * r + c
        if (Number.isFinite(t) && t <= 6000) {
          curveData.push({ x: r, y: t })
        }
      }
    }

    const yCandidates = [
      ...barData.map((p) => p.y),
      ...curveData.map((p) => p.y),
      Number.isFinite(tt) ? tt : 0,
    ].filter((v) => Number.isFinite(v))
    const yMax = Math.min(6000, Math.max(1, ...yCandidates) * 1.1)

    const vline = Number.isFinite(tr) && tr >= xMin && tr <= xMax
      ? [
          { x: tr, y: 0 },
          { x: tr, y: yMax },
        ]
      : []

    const hline = Number.isFinite(tt) && tt > 0
      ? [
          { x: xMin, y: tt },
          { x: xMax, y: tt },
        ]
      : []

    this.chart = new Chart(this.canvasTarget, {
      type: "bar",
      data: {
        datasets: [
          {
            type: "bar",
            label: "中央値（bin）",
            data: barData,
            backgroundColor: "rgba(59,130,246,0.25)",
            borderColor: "rgba(59,130,246,0.55)",
            borderWidth: 1,
            parsing: false,
            barThickness: 8,
            maxBarThickness: 12,
          },
          {
            type: "line",
            label: "推定曲線",
            data: curveData,
            borderColor: "rgba(16,185,129,0.95)",
            borderWidth: 2,
            pointRadius: 0,
            tension: 0.15,
            parsing: false,
          },
          {
            type: "line",
            label: "目標R",
            data: vline,
            borderColor: "rgba(15,23,43,0.35)",
            borderWidth: 1,
            borderDash: [4, 4],
            pointRadius: 0,
            parsing: false,
          },
          {
            type: "line",
            label: "目標時間",
            data: hline,
            borderColor: "rgba(245,158,11,0.85)",
            borderWidth: 1,
            borderDash: [4, 4],
            pointRadius: 0,
            parsing: false,
          },
        ],
      },
      options: {
        responsive: true,
        maintainAspectRatio: false,
        animation: false,
        resizeDelay: 100,
        layout: {
          padding: { left: 10, right: 10, top: 0, bottom: 0 },
        },
        plugins: {
          legend: {
            display: true,
            labels: { boxWidth: 10, boxHeight: 10 },
          },
          tooltip: {
            callbacks: {
              label: (ctx) => {
                if (ctx.dataset.type === "bar" || ctx.dataset.label === "中央値（bin）") {
                  const sec = Number(ctx.parsed.y)
                  const leastRating = Number(ctx.parsed.x)
                  const bin = this.findBinByLeastRating(leastRating)
                  const weight = bin ? Number(bin.weight) : NaN
                  const rate = this.calcCorrectRate(bin)

                  const parts = [`中央値: ${Math.round(sec)}s`]
                  if (Number.isFinite(weight)) parts.push(`母集団数: ${Math.round(weight)}`)
                  if (Number.isFinite(rate)) parts.push(`正答率: ${(rate * 100).toFixed(1)}%`)
                  return parts.join(" / ")
                }
                return `${ctx.dataset.label}: ${Math.round(ctx.parsed.y)}s`
              },
            },
          },
        },
        scales: {
          x: {
            type: "linear",
            min: xMin,
            max: xMax,
            offset: false,
            grid: { color: "rgba(15,23,43,0.08)" },
            ticks: {
              stepSize: 400,
              callback: (v) => String(v),
            },
            title: { display: true, text: "Rating" },
          },
          y: {
            min: 0,
            max: yMax,
            grid: { color: "rgba(15,23,43,0.08)" },
            ticks: {
              mirror: true,
              padding: 6,
              callback: (v) => `${Math.round(Number(v) / 60)}m`,
            },
            title: { display: false, text: "Time" },
          },
        },
      },
    })
  }

  // detailsを開いた直後はレイアウトが確定していないことがあるため、描画を少し遅らせる
  queueRender(data) {
    if (!this.element.open) return
    const token = ++this.renderToken
    requestAnimationFrame(() => {
      requestAnimationFrame(() => {
        if (this.renderToken !== token) return
        if (!this.element.open) return
        this.renderChart(data)
      })
    })
  }

  renderFormula({ a, b, c, k, hasCurve }) {
    if (!this.hasFormulaTarget) return
    if (!hasCurve) {
      this.formulaTarget.textContent = "（パラメータ未作成）"
      return
    }

    // t: 秒, R: Rating
    // MathMLで数式を表示
    const faML = this.formatParamForMathML(a)
    const fbML = this.formatParamForMathML(b)
    const fcML = this.formatParamForMathML(c)
    const fkML = this.formatParamForMathML(k)

    const mathML = `
      <math xmlns="http://www.w3.org/1998/Math/MathML">
        <mrow>
          <mi>T</mi>
          <mo>(</mo>
          <mi>R</mi>
          <mo>)</mo>
          <mo>=</mo>
          ${faML}
          <mo>⁢</mo>
          <msup>
            <mi>e</mi>
            <mrow>
              ${fkML}
              <mo>⁢</mo>
              <mi>R</mi>
            </mrow>
          </msup>
          ${Number(b) >= 0 ? "<mo>+</mo>" : "<mo>-</mo>"}
          ${this.formatParamForMathML(Math.abs(b))}
          <mo>⁢</mo>
          <mi>R</mi>
          <mo>+</mo>
          ${fcML}
        </mrow>
      </math>
    `.trim()
    this.formulaTarget.innerHTML = mathML
  }

  // MathML用の数値フォーマット（有効数字4桁、指数表記は10^n形式）
  formatParamForMathML(n) {
    const x = Number(n)
    if (!Number.isFinite(x)) return "<mn>--</mn>"
    
    const ax = Math.abs(x)
    
    // 指数表記が必要な場合（1000以上または0.01未満）
    if (ax !== 0 && (ax >= 1000 || ax < 0.01)) {
      // 有効数字4桁で指数表記に変換
      const expStr = x.toExponential(3) // 有効数字4桁（例: 1.234e+3）
      const match = expStr.match(/^([+-]?\d+\.?\d*)e([+-]?\d+)$/)
      
      if (match) {
        const mantissa = parseFloat(match[1])
        const exponent = parseInt(match[2])
        
        // MathML形式で10^nを生成
        if (exponent === 0) {
          return `<mn>${mantissa}</mn>`
        } else {
          return `<mrow><mn>${mantissa}</mn><mo>×</mo><msup><mn>10</mn><mn>${exponent}</mn></msup></mrow>`
        }
      }
    }
    
    // 通常の数値（有効数字4桁に丸める）
    // 有効数字4桁にするため、数値の大きさに応じて適切に丸める
    if (ax === 0) {
      return "<mn>0</mn>"
    }
    
    // 有効数字4桁にする
    const magnitude = Math.floor(Math.log10(ax))
    const factor = Math.pow(10, 3 - magnitude)
    const rounded = Math.round(x * factor) / factor
    
    return `<mn>${rounded}</mn>`
  }

  // least_ratingに一致するbinを探す
  findBinByLeastRating(leastRating) {
    const lr = Number(leastRating)
    if (!Number.isFinite(lr)) return null
    const bins = Array.isArray(this.bins) ? this.bins : []
    return bins.find((b) => Number(b?.least_rating) === lr) || null
  }

  // 正答率 = solve_count / all_count
  calcCorrectRate(bin) {
    if (!bin) return NaN
    const solve = Number(bin.solve_count)
    const all = Number(bin.all_count)
    if (!Number.isFinite(solve) || !Number.isFinite(all) || all <= 0) return NaN
    return solve / all
  }

  destroyChart() {
    if (this.chart) {
      this.chart.destroy()
      this.chart = null
    }
  }
}


