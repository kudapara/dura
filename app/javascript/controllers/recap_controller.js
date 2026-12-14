// The recap share card: draws the month or year on a canvas in Dura's own
// look (a quiet surface card on the page background) at story (1080x1920) or
// square (1080x1080), then hands the PNG to the Web Share API with a download
// fallback. Colors and fonts come from the app's CSS tokens, never from
// constants here, so the card matches the table.
import { Controller } from "@hotwired/stimulus"

const SIZES = { story: [1080, 1920], square: [1080, 1080] }

// Custom properties hold light-dark() and var() chains, which a canvas can't
// read, so each colour is resolved through a probe element's computed colour.
function tokens() {
  const probe = document.createElement("span")
  probe.style.display = "none"
  document.body.appendChild(probe)
  const color = (name) => {
    probe.style.color = `var(${name})`
    return getComputedStyle(probe).color
  }
  const font = getComputedStyle(document.documentElement).getPropertyValue("--font").trim() || "system-ui, sans-serif"
  const t = {
    table: color("--bg"),
    paper: color("--surface"),
    paper2: color("--surface-2"),
    ink: color("--text"),
    soft: color("--text-2"),
    accent: color("--accent"),
    accentSoft: color("--accent-soft"),
    accentText: color("--accent-text"),
    track: color("--env-track"),
    line: color("--line"),
    shadow: color("--scrim"),
    hand: font,
    ui: font
  }
  probe.remove()
  return t
}

function roundRect(ctx, x, y, w, h, r) {
  ctx.beginPath()
  ctx.roundRect(x, y, w, h, r)
}

export default class extends Controller {
  static targets = [ "canvas", "amounts", "name", "status" ]
  static values = { card: Object, cardUrl: String, period: String }

  connect() {
    this.expose()
    this.element.dataset.recapReady = "1"
    this.draw()
    document.fonts?.ready.then(() => this.draw())
  }

  disconnect() {
    delete window.DuraRecap
  }

  // The renderer is reachable from the page (and from a system test) without
  // going through the share sheet, which headless browsers can't open.
  expose() {
    window.DuraRecap = { render: (size = "story") => this.render(size), card: () => this.cardValue }
  }

  size() {
    const picked = this.element.querySelector("input[name=recap-size]:checked")
    return picked?.value === "square" ? "square" : "story"
  }

  sizeChanged() {
    this.draw()
  }

  // Amounts and the household name are opt-in, so they come from the server
  // again rather than sitting in the page waiting to be shown.
  async toggle() {
    const url = new URL(this.cardUrlValue, window.location.origin)
    url.searchParams.set("amounts", this.hasAmountsTarget && this.amountsTarget.checked ? "1" : "0")
    url.searchParams.set("name", this.hasNameTarget && this.nameTarget.checked ? "1" : "0")
    try {
      const response = await fetch(url, { headers: { Accept: "application/json" } })
      if (!response.ok) throw new Error(`HTTP ${response.status}`)
      this.cardValue = await response.json()
    } catch (error) {
      this.status("Couldn't update the card. Try again.")
      return
    }
    this.draw()
    this.status("")
  }

  draw() {
    const [ width, height ] = SIZES[this.size()]
    const canvas = this.canvasTarget
    canvas.width = width
    canvas.height = height
    this.paint(canvas)
  }

  render(size = "story") {
    const [ width, height ] = SIZES[size] || SIZES.story
    const canvas = document.createElement("canvas")
    canvas.width = width
    canvas.height = height
    this.paint(canvas)
    return canvas.toDataURL("image/png")
  }

  async share() {
    const [ width, height ] = SIZES[this.size()]
    const canvas = document.createElement("canvas")
    canvas.width = width
    canvas.height = height
    this.paint(canvas)

    canvas.toBlob(async (blob) => {
      const file = new File([ blob ], `dura-recap-${this.periodValue}-${this.size()}.png`, { type: "image/png" })
      if (navigator.canShare?.({ files: [ file ] })) {
        try {
          await navigator.share({ files: [ file ], title: "My Dura recap" })
          return
        } catch (error) {
          if (error.name === "AbortError") return
        }
      }
      const link = document.createElement("a")
      link.href = URL.createObjectURL(blob)
      link.download = file.name
      link.click()
      setTimeout(() => URL.revokeObjectURL(link.href), 10_000)
      this.status(`Saved ${file.name}.`)
    }, "image/png")
  }

  status(text) {
    if (this.hasStatusTarget) this.statusTarget.textContent = text
  }

  // --- Drawing ---------------------------------------------------------------

  paint(canvas) {
    const ctx = canvas.getContext("2d")
    const W = canvas.width
    const H = canvas.height
    const t = tokens()
    const card = this.cardValue || {}
    const tall = H > 1400

    this.table(ctx, W, H, t)

    const cardX = 60
    const cardY = Math.round(H * (tall ? 0.075 : 0.075))
    const cardW = W - 120
    const cardH = Math.round(H * 0.85)
    this.paper(ctx, cardX, cardY, cardW, cardH, t)

    const pad = tall ? 68 : 60
    const x = cardX + pad
    const right = cardX + cardW - pad
    let y = cardY + (tall ? 150 : 120)

    ctx.textAlign = "left"
    ctx.textBaseline = "alphabetic"
    ctx.fillStyle = t.soft
    ctx.font = `600 ${tall ? 34 : 30}px ${t.hand}`
    ctx.fillText("Dura", x, y - 58)
    ctx.textAlign = "right"
    ctx.fillText(card.label || "", right, y - 58)
    ctx.textAlign = "left"

    const amounts = card.cash_in !== undefined
    const headline = amounts ? (card.spent || "") : `${card.spent_share ?? 0}%`
    const caption = amounts ? "spent this period"
      : (card.kind === "year" ? "of what came in, spent" : "of the month's budget, spent")

    ctx.fillStyle = t.ink
    ctx.font = `600 ${tall ? 128 : 104}px ${t.ui}`
    ctx.fillText(headline, x, y + (tall ? 74 : 56))

    y += tall ? 128 : 104
    ctx.fillStyle = t.soft
    ctx.font = `600 ${tall ? 34 : 30}px ${t.ui}`
    ctx.fillText(caption, x, y)
    y += tall ? 70 : 56

    const rows = amounts
      ? [ [ "Came in", card.cash_in ], [ "Saved to the piggy", card.saved ], [ "Exchange cost", card.exchange ] ]
      : [ [ "Entries recorded", String(card.entries ?? 0) ],
          [ "Stamps earned", String((card.stamps || []).length) ],
          [ "Best streak", `${card.streak ?? 0} ${card.streak === 1 ? "day" : "days"}` ] ]

    ctx.font = `600 ${tall ? 34 : 30}px ${t.ui}`
    rows.forEach(([ label, value ]) => {
      ctx.strokeStyle = t.line
      ctx.lineWidth = 2
      ctx.beginPath()
      ctx.moveTo(x, y - 30)
      ctx.lineTo(right, y - 30)
      ctx.stroke()
      ctx.fillStyle = t.soft
      ctx.textAlign = "left"
      ctx.fillText(label, x, y)
      ctx.fillStyle = t.ink
      ctx.textAlign = "right"
      ctx.fillText(String(value ?? ""), right, y)
      ctx.textAlign = "left"
      y += tall ? 68 : 58
    })

    y += tall ? 46 : 30
    const top = (card.top || []).slice(0, tall ? 3 : 2)
    if (top.length) {
      ctx.fillStyle = t.soft
      ctx.font = `600 ${tall ? 30 : 26}px ${t.hand}`
      ctx.fillText("Where it went", x, y)
      y += tall ? 58 : 46
      top.forEach((row) => {
        ctx.fillStyle = t.ink
        ctx.font = `500 ${tall ? 32 : 28}px ${t.ui}`
        ctx.fillText(row.name, x, y)
        ctx.textAlign = "right"
        ctx.fillStyle = t.soft
        ctx.fillText(row.spent ? `${row.spent} · ${row.share}%` : `${row.share}%`, right, y)
        ctx.textAlign = "left"
        ctx.fillStyle = t.track
        roundRect(ctx, x, y + 18, right - x, 6, 3)
        ctx.fill()
        ctx.fillStyle = t.accent
        roundRect(ctx, x, y + 18, Math.max(6, (right - x) * Math.min(row.share, 100) / 100), 6, 3)
        ctx.fill()
        y += tall ? 96 : 78
      })
    }

    y += tall ? 42 : 24
    const stamps = (card.stamps || []).slice(0, tall ? 6 : 3)
    if (stamps.length) {
      const tile = tall ? 132 : 112
      const gap = tall ? 22 : 18
      const perRow = Math.max(1, Math.floor((right - x + gap) / (tile + gap)))
      const rowsCount = Math.ceil(stamps.length / perRow)
      const blockH = (tall ? 56 : 44) + rowsCount * tile + (rowsCount - 1) * gap
      // On the tall card, stamps sit just above the footer, so the empty
      // notebook space falls in the middle where it reads as breathing room.
      if (tall) y = Math.max(y, cardY + cardH - (card.household ? 340 : 310) - blockH)
      ctx.fillStyle = t.soft
      ctx.font = `600 ${tall ? 30 : 26}px ${t.hand}`
      ctx.fillText("Stamps earned", x, y)
      y += tall ? 56 : 44
      stamps.forEach((stamp, i) => {
        this.stampTile(ctx, x + (i % perRow) * (tile + gap), y + Math.floor(i / perRow) * (tile + gap), tile, t, stamp)
      })
      y += rowsCount * tile + (rowsCount - 1) * gap
    }

    ctx.textAlign = "center"
    ctx.fillStyle = t.soft
    ctx.font = `600 ${tall ? 30 : 26}px ${t.ui}`
    ctx.fillText("dura.muchiround.com", W / 2, cardY + cardH - (card.household ? 82 : 52))
    if (card.household) {
      ctx.fillStyle = t.ink
      ctx.font = `600 ${tall ? 30 : 26}px ${t.hand}`
      ctx.fillText(card.household, W / 2, cardY + cardH - 38)
    }
    ctx.textAlign = "left"
  }

  table(ctx, W, H, t) {
    ctx.fillStyle = t.table
    ctx.fillRect(0, 0, W, H)
  }

  paper(ctx, x, y, w, h, t) {
    ctx.save()
    ctx.shadowColor = t.shadow
    ctx.shadowBlur = 48
    ctx.shadowOffsetY = 16
    ctx.fillStyle = t.paper
    roundRect(ctx, x, y, w, h, 28)
    ctx.fill()
    ctx.restore()
    ctx.save()
    ctx.strokeStyle = t.line
    ctx.lineWidth = 2
    roundRect(ctx, x, y, w, h, 28)
    ctx.stroke()
    ctx.restore()
  }

  // A stamp: a soft tile with a check seal and the stamp's name.
  stampTile(ctx, x, y, size, t, stamp) {
    ctx.save()
    ctx.fillStyle = t.paper2
    roundRect(ctx, x, y, size, size, 16)
    ctx.fill()
    ctx.strokeStyle = t.line
    ctx.lineWidth = 2
    roundRect(ctx, x, y, size, size, 16)
    ctx.stroke()

    const cx = x + size / 2, cy = y + size * 0.36, r = size * 0.16
    ctx.fillStyle = t.accentSoft
    ctx.beginPath()
    ctx.arc(cx, cy, r, 0, Math.PI * 2)
    ctx.fill()
    ctx.strokeStyle = t.accentText
    ctx.lineWidth = Math.max(3, size * 0.03)
    ctx.lineCap = "round"
    ctx.lineJoin = "round"
    ctx.beginPath()
    ctx.moveTo(cx - r * 0.45, cy + r * 0.02)
    ctx.lineTo(cx - r * 0.1, cy + r * 0.36)
    ctx.lineTo(cx + r * 0.5, cy - r * 0.3)
    ctx.stroke()

    ctx.textAlign = "center"
    ctx.fillStyle = t.soft
    ctx.font = `500 ${size * 0.11}px ${t.ui}`
    this.wrap(ctx, stamp.name || "", x + size / 2, y + size * 0.7, size - 22, size * 0.13, 2)
    ctx.textAlign = "left"
    ctx.restore()
  }

  wrap(ctx, text, cx, y, maxWidth, lineHeight, maxLines = 2) {
    const words = text.split(/\s+/)
    let line = ""
    let lines = 0
    for (const word of words) {
      const next = line ? `${line} ${word}` : word
      if (ctx.measureText(next).width > maxWidth && line) {
        ctx.fillText(line, cx, y + lines * lineHeight)
        lines += 1
        line = word
        if (lines >= maxLines) return
      } else {
        line = next
      }
    }
    if (line && lines < maxLines) ctx.fillText(line, cx, y + lines * lineHeight)
  }
}
