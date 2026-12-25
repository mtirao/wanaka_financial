import {
  createChart,
  CandlestickSeries,
  HistogramSeries,
  LineSeries,
  ColorType,
  CrosshairMode,
  LineStyle,
  createSeriesMarkers,
} from "../vendor/lightweight-charts.mjs"

function isDarkMode() {
  if (document.documentElement.classList.contains("dark")) return true
  if (document.documentElement.classList.contains("light")) return false
  return window.matchMedia && window.matchMedia("(prefers-color-scheme: dark)").matches
}

function themeOptions(dark) {
  return {
    layout: {
      background: { type: ColorType.Solid, color: "transparent" },
      textColor: dark ? "#94a3b8" : "#475569",
      fontFamily: "Inter, ui-sans-serif, system-ui, -apple-system, sans-serif",
      fontSize: 11,
    },
    grid: {
      vertLines: { color: dark ? "rgba(51, 65, 85, 0.35)" : "rgba(226, 232, 240, 0.75)" },
      horzLines: { color: dark ? "rgba(51, 65, 85, 0.35)" : "rgba(226, 232, 240, 0.75)" },
    },
    crosshair: {
      mode: CrosshairMode.Normal,
      vertLine: {
        color: dark ? "rgba(148, 163, 184, 0.45)" : "rgba(100, 116, 139, 0.45)",
        labelBackgroundColor: dark ? "#1e293b" : "#0f172a",
      },
      horzLine: {
        color: dark ? "rgba(148, 163, 184, 0.45)" : "rgba(100, 116, 139, 0.45)",
        labelBackgroundColor: dark ? "#1e293b" : "#0f172a",
      },
    },
    rightPriceScale: {
      borderColor: dark ? "rgba(51, 65, 85, 0.6)" : "rgba(203, 213, 225, 0.9)",
    },
    timeScale: {
      borderColor: dark ? "rgba(51, 65, 85, 0.6)" : "rgba(203, 213, 225, 0.9)",
      timeVisible: true,
      secondsVisible: false,
    },
  }
}

function fmtPrice(val, currency) {
  if (typeof val !== "number" || Number.isNaN(val)) return "—"
  const formatted = val.toLocaleString(undefined, {
    minimumFractionDigits: 2,
    maximumFractionDigits: val < 10 ? 4 : 2,
  })
  return currency ? `${currency} ${formatted}` : formatted
}

function fmtVolume(val) {
  if (typeof val !== "number" || Number.isNaN(val)) return "—"
  if (val >= 1e9) return `${(val / 1e9).toFixed(2)}B`
  if (val >= 1e6) return `${(val / 1e6).toFixed(2)}M`
  if (val >= 1e3) return `${(val / 1e3).toFixed(1)}K`
  return Math.round(val).toString()
}

export const EquityCandleChart = {
  mounted() {
    this.mainEl = this.el.querySelector("[data-main-pane]")
    this.rsiWrap = this.el.querySelector("[data-rsi-wrap]")
    this.rsiEl = this.el.querySelector("[data-rsi-pane]")
    this.macdWrap = this.el.querySelector("[data-macd-wrap]")
    this.macdEl = this.el.querySelector("[data-macd-pane]")
    this.readoutEl = this.el.querySelector("[data-ohlcv-bar]")

    this.payload = null
    this.overlays = {
      sma: true,
      bollinger: false,
      position: true,
      levels: false,
      rsi: true,
      macd: true,
    }
    this.priceLines = []
    this.markersApi = null
    this.syncingRange = false

    this.initCharts()

    const initialPayload = this.parseJsonAttr("data-chart-payload")
    const initialOverlays = this.parseJsonAttr("data-overlays")
    if (initialOverlays) this.overlays = { ...this.overlays, ...initialOverlays }
    if (initialPayload) this.applyPayload(initialPayload)

    this.handleEvent("chart:update", (payload) => {
      this.applyPayload(payload)
    })

    this.handleEvent("chart:overlays", (overlays) => {
      this.overlays = { ...this.overlays, ...overlays }
      this.applyOverlayVisibility()
    })

    this.resizeObserver = new ResizeObserver(() => this.handleResize())
    this.resizeObserver.observe(this.el)

    this.darkMql = window.matchMedia("(prefers-color-scheme: dark)")
    this.onThemeChange = () => this.applyTheme()
    if (this.darkMql && this.darkMql.addEventListener) {
      this.darkMql.addEventListener("change", this.onThemeChange)
    }

    this.classObserver = new MutationObserver(this.onThemeChange)
    this.classObserver.observe(document.documentElement, {
      attributes: true,
      attributeFilter: ["class"],
    })
  },

  updated() {
    const attrOverlays = this.parseJsonAttr("data-overlays")
    if (attrOverlays) {
      this.overlays = { ...this.overlays, ...attrOverlays }
      this.applyOverlayVisibility()
    }
  },

  destroyed() {
    if (this.resizeObserver) this.resizeObserver.disconnect()
    if (this.classObserver) this.classObserver.disconnect()
    if (this.darkMql && this.darkMql.removeEventListener) {
      this.darkMql.removeEventListener("change", this.onThemeChange)
    }
    if (this.mainChart) this.mainChart.remove()
    if (this.rsiChart) this.rsiChart.remove()
    if (this.macdChart) this.macdChart.remove()
  },

  parseJsonAttr(name) {
    const raw = this.el.getAttribute(name)
    if (!raw) return null
    try {
      return JSON.parse(raw)
    } catch {
      return null
    }
  },

  initCharts() {
    const dark = isDarkMode()
    const baseOpts = themeOptions(dark)
    const width = Math.max(280, this.el.clientWidth || 640)

    // 1. Main Candlestick + Volume + Overlays Pane
    this.mainChart = createChart(this.mainEl, {
      ...baseOpts,
      width,
      height: 370,
    })

    this.candleSeries = this.mainChart.addSeries(CandlestickSeries, {
      upColor: "#10b981",
      downColor: "#f43f5e",
      borderVisible: false,
      wickUpColor: "#10b981",
      wickDownColor: "#f43f5e",
    })

    this.volumeSeries = this.mainChart.addSeries(HistogramSeries, {
      priceFormat: { type: "volume" },
      priceScaleId: "volume",
      lastValueVisible: false,
      priceLineVisible: false,
    })
    this.mainChart.priceScale("volume").applyOptions({
      scaleMargins: { top: 0.82, bottom: 0 },
    })

    this.sma20Series = this.mainChart.addSeries(LineSeries, {
      color: "#0ea5e9",
      lineWidth: 1.5,
      priceLineVisible: false,
      lastValueVisible: false,
      crosshairMarkerVisible: false,
    })
    this.sma50Series = this.mainChart.addSeries(LineSeries, {
      color: "#f59e0b",
      lineWidth: 1.5,
      priceLineVisible: false,
      lastValueVisible: false,
      crosshairMarkerVisible: false,
    })
    this.sma200Series = this.mainChart.addSeries(LineSeries, {
      color: "#8b5cf6",
      lineWidth: 1.8,
      priceLineVisible: false,
      lastValueVisible: false,
      crosshairMarkerVisible: false,
    })

    this.bbUpperSeries = this.mainChart.addSeries(LineSeries, {
      color: "rgba(100, 116, 139, 0.55)",
      lineWidth: 1,
      lineStyle: LineStyle.Dashed,
      priceLineVisible: false,
      lastValueVisible: false,
      crosshairMarkerVisible: false,
    })
    this.bbLowerSeries = this.mainChart.addSeries(LineSeries, {
      color: "rgba(100, 116, 139, 0.55)",
      lineWidth: 1,
      lineStyle: LineStyle.Dashed,
      priceLineVisible: false,
      lastValueVisible: false,
      crosshairMarkerVisible: false,
    })

    this.markersApi = createSeriesMarkers(this.candleSeries, [])

    // 2. RSI(14) Sub-pane
    if (this.rsiEl) {
      this.rsiChart = createChart(this.rsiEl, {
        ...baseOpts,
        width,
        height: 112,
        timeScale: { ...baseOpts.timeScale, visible: false },
      })
      this.rsiSeries = this.rsiChart.addSeries(LineSeries, {
        color: "#0ea5e9",
        lineWidth: 1.8,
        priceLineVisible: false,
      })
      this.rsiSeries.createPriceLine({
        price: 70,
        color: "rgba(244, 63, 94, 0.55)",
        lineWidth: 1,
        lineStyle: LineStyle.Dashed,
        axisLabelVisible: true,
        title: "70",
      })
      this.rsiSeries.createPriceLine({
        price: 30,
        color: "rgba(16, 185, 129, 0.55)",
        lineWidth: 1,
        lineStyle: LineStyle.Dashed,
        axisLabelVisible: true,
        title: "30",
      })
    }

    // 3. MACD(12, 26, 9) Sub-pane
    if (this.macdEl) {
      this.macdChart = createChart(this.macdEl, {
        ...baseOpts,
        width,
        height: 120,
      })
      this.macdHistSeries = this.macdChart.addSeries(HistogramSeries, {
        priceLineVisible: false,
        lastValueVisible: false,
      })
      this.macdLineSeries = this.macdChart.addSeries(LineSeries, {
        color: "#0ea5e9",
        lineWidth: 1.5,
        priceLineVisible: false,
        lastValueVisible: false,
      })
      this.macdSignalSeries = this.macdChart.addSeries(LineSeries, {
        color: "#f59e0b",
        lineWidth: 1.5,
        priceLineVisible: false,
        lastValueVisible: false,
      })
    }

    // Synchronize visible logical ranges across active charts
    const charts = [this.mainChart, this.rsiChart, this.macdChart].filter(Boolean)
    charts.forEach((src) => {
      src.timeScale().subscribeVisibleLogicalRangeChange((range) => {
        if (this.syncingRange || !range) return
        this.syncingRange = true
        charts.forEach((dst) => {
          if (dst !== src) {
            try {
              dst.timeScale().setVisibleLogicalRange(range)
            } catch {
              // ignore if target chart has fewer points
            }
          }
        })
        this.syncingRange = false
      })
    })

    // Live OHLCV Crosshair Readout
    this.mainChart.subscribeCrosshairMove((param) => {
      if (!this.payload || !this.payload.bars || this.payload.bars.length === 0) return
      if (!param || !param.time) {
        this.renderReadout(this.payload.bars[this.payload.bars.length - 1])
        return
      }
      const bar = this.barLookup && this.barLookup.get(String(param.time))
      if (bar) this.renderReadout(bar)
    })
  },

  applyPayload(payload) {
    this.payload = payload
    const bars = Array.isArray(payload.bars) ? payload.bars : []
    this.barLookup = new Map(bars.map((b) => [String(b.time), b]))

    const candles = bars.map((b) => ({
      time: b.time,
      open: b.open,
      high: b.high,
      low: b.low,
      close: b.close,
    }))
    const volumes = bars.map((b) => ({
      time: b.time,
      value: b.volume || 0,
      color: b.close >= b.open ? "rgba(16, 185, 129, 0.28)" : "rgba(244, 63, 94, 0.28)",
    }))

    this.candleSeries.setData(candles)
    this.volumeSeries.setData(volumes)

    const s = payload.series || {}
    this.sma20Series.setData(s.sma20 || [])
    this.sma50Series.setData(s.sma50 || [])
    this.sma200Series.setData(s.sma200 || [])
    this.bbUpperSeries.setData(s.bb_upper || [])
    this.bbLowerSeries.setData(s.bb_lower || [])

    if (this.rsiSeries) {
      this.rsiSeries.setData(s.rsi14 || [])
    }

    if (this.macdHistSeries) {
      const hist = (s.macd_histogram || []).map((pt) => ({
        time: pt.time,
        value: pt.value,
        color: pt.value >= 0 ? "rgba(16, 185, 129, 0.55)" : "rgba(244, 63, 94, 0.55)",
      }))
      this.macdHistSeries.setData(hist)
      this.macdLineSeries.setData(s.macd_line || [])
      this.macdSignalSeries.setData(s.macd_signal || [])
    }

    this.applyOverlayVisibility()

    if (bars.length > 0) {
      this.renderReadout(bars[bars.length - 1])
      this.mainChart.timeScale().fitContent()
      if (this.rsiChart) this.rsiChart.timeScale().fitContent()
      if (this.macdChart) this.macdChart.timeScale().fitContent()
    }
  },

  applyOverlayVisibility() {
    const ov = this.overlays

    this.sma20Series.applyOptions({ visible: !!ov.sma })
    this.sma50Series.applyOptions({ visible: !!ov.sma })
    this.sma200Series.applyOptions({ visible: !!ov.sma })

    this.bbUpperSeries.applyOptions({ visible: !!ov.bollinger })
    this.bbLowerSeries.applyOptions({ visible: !!ov.bollinger })

    // Clear and rebuild price lines (cost basis + support/resistance)
    this.priceLines.forEach((pl) => {
      try {
        this.candleSeries.removePriceLine(pl)
      } catch {
        // already removed
      }
    })
    this.priceLines = []

    if (this.payload) {
      if (ov.position && typeof this.payload.avg_cost === "number" && this.payload.avg_cost > 0) {
        this.priceLines.push(
          this.candleSeries.createPriceLine({
            price: this.payload.avg_cost,
            color: "#059669",
            lineWidth: 2,
            lineStyle: LineStyle.Dashed,
            axisLabelVisible: true,
            title: "Avg Cost",
          })
        )
      }

      if (ov.levels) {
        ;(this.payload.support_levels || []).forEach((lvl) => {
          this.priceLines.push(
            this.candleSeries.createPriceLine({
              price: lvl,
              color: "rgba(16, 185, 129, 0.5)",
              lineWidth: 1,
              lineStyle: LineStyle.Dotted,
              axisLabelVisible: true,
              title: "Support",
            })
          )
        })
        ;(this.payload.resistance_levels || []).forEach((lvl) => {
          this.priceLines.push(
            this.candleSeries.createPriceLine({
              price: lvl,
              color: "rgba(244, 63, 94, 0.5)",
              lineWidth: 1,
              lineStyle: LineStyle.Dotted,
              axisLabelVisible: true,
              title: "Resistance",
            })
          )
        })
      }

      if (this.markersApi) {
        const markers = ov.position && Array.isArray(this.payload.trade_markers)
          ? this.payload.trade_markers
          : []
        this.markersApi.setMarkers(markers)
      }
    }

    if (this.rsiWrap) {
      this.rsiWrap.classList.toggle("hidden", !ov.rsi)
    }
    if (this.macdWrap) {
      this.macdWrap.classList.toggle("hidden", !ov.macd)
    }

    requestAnimationFrame(() => this.handleResize())
  },

  renderReadout(bar) {
    if (!this.readoutEl || !bar) return
    const curr = (this.payload && this.payload.currency) || ""
    const isUp = bar.close >= bar.open
    const toneClass = isUp
      ? "text-emerald-600 dark:text-emerald-400"
      : "text-rose-600 dark:text-rose-400"

    this.readoutEl.innerHTML = `
      <span class="font-medium text-slate-500 dark:text-slate-400">${bar.time}</span>
      <span>O <strong class="font-semibold text-slate-900 dark:text-slate-100">${fmtPrice(bar.open, "")}</strong></span>
      <span>H <strong class="font-semibold text-slate-900 dark:text-slate-100">${fmtPrice(bar.high, "")}</strong></span>
      <span>L <strong class="font-semibold text-slate-900 dark:text-slate-100">${fmtPrice(bar.low, "")}</strong></span>
      <span>C <strong class="font-semibold ${toneClass}">${fmtPrice(bar.close, curr)}</strong></span>
      <span>Vol <strong class="font-semibold text-slate-700 dark:text-slate-300">${fmtVolume(bar.volume)}</strong></span>
    `
  },

  applyTheme() {
    const opts = themeOptions(isDarkMode())
    if (this.mainChart) this.mainChart.applyOptions(opts)
    if (this.rsiChart) this.rsiChart.applyOptions({ ...opts, timeScale: { ...opts.timeScale, visible: false } })
    if (this.macdChart) this.macdChart.applyOptions(opts)
  },

  handleResize() {
    const width = Math.max(280, this.el.clientWidth || 640)
    if (this.mainChart) this.mainChart.applyOptions({ width })
    if (this.rsiChart && this.rsiWrap && !this.rsiWrap.classList.contains("hidden")) {
      this.rsiChart.applyOptions({ width })
    }
    if (this.macdChart && this.macdWrap && !this.macdWrap.classList.contains("hidden")) {
      this.macdChart.applyOptions({ width })
    }
  },
}
