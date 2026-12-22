import { Socket } from "phoenix"
import { LiveSocket } from "phoenix_live_view"

const csrfToken = document.querySelector("meta[name='csrf-token']")?.getAttribute("content")
const liveSocket = new LiveSocket("/live", Socket, {
  longPollFallbackMs: 2500,
  params: { _csrf_token: csrfToken }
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
