import { Socket } from "phoenix"
import { LiveSocket } from "phoenix_live_view"

const Hooks = {
  CopyButton: {
    mounted() {
      this.el.addEventListener("click", async () => {
        const text = this.el.dataset.copyText || ""
        if (!text) return
        try {
          await navigator.clipboard.writeText(text)
          const label = this.el.querySelector("[data-copy-label]") || this.el
          const orig = label.textContent
          label.textContent = "Copied!"
          setTimeout(() => {
            label.textContent = orig
          }, 1800)
        } catch (_err) {
          // Fallback selection for older browsers
          const targetId = this.el.dataset.copyTarget
          const input = targetId && document.getElementById(targetId)
          if (input) {
            input.select()
            document.execCommand("copy")
          }
        }
      })
    }
  }
}

const csrfToken = document.querySelector("meta[name='csrf-token']")?.getAttribute("content")
const liveSocket = new LiveSocket("/live", Socket, {
  longPollFallbackMs: 2500,
  params: { _csrf_token: csrfToken },
  hooks: Hooks
})

// Global top progress bar for LiveView navigation and server-side processing
let progressTimer = null
const getProgressBar = () => document.getElementById("wanaka-progress-bar")

window.addEventListener("phx:page-loading-start", () => {
  clearTimeout(progressTimer)
  progressTimer = setTimeout(() => {
    const bar = getProgressBar()
    if (bar) bar.classList.remove("opacity-0")
  }, 120)
})

window.addEventListener("phx:page-loading-stop", () => {
  clearTimeout(progressTimer)
  progressTimer = null
  const bar = getProgressBar()
  if (bar) bar.classList.add("opacity-0")
})

liveSocket.connect()
window.liveSocket = liveSocket
