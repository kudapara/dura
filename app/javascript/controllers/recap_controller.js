// The recap share card: draws the month or year on a canvas in Dura's own
// look (paper on the table, tape, postage stamps) at story (1080x1920) or
// square (1080x1080), then hands the PNG to the Web Share API with a download
// fallback. Colors and fonts come from the app's CSS tokens, never from
// constants here, so the card matches the table.
import { Controller } from "@hotwired/stimulus"

const SIZES = { story: [1080, 1920], square: [1080, 1080] }

function tokens() {
  const style = getComputedStyle(document.documentElement)
  const get = (name, fallback) => (style.getPropertyValue(name) || fallback).trim()
  return {
    table: get("--table", "#EEE4D3"),
    paper: get("--paper", "#FFF9EC"),
    ink: get("--ink", "#2B2018"),
    soft: get("--ink-soft", "#5C4A39"),
    kraft: get("--kraft", "#CDA772"),
    kraftD: get("--kraft-d", "#AE8650"),
    tape: get("--tape", "rgba(240,225,170,.75)"),
    stamp: get("--stamp", "#C2402D"),
    gold: get("--gold", "#E8B93A"),
    line: get("--line", "rgba(70,45,20,.15)"),
    hand: get("--hand", "Kalam, cursive"),
    ui: get("--ui", "system-ui, sans-serif")
  }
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
    this.tape(ctx, W / 2, cardY + 2, t)

    const pad = tall ? 68 : 60
    const x = cardX + pad
    const right = cardX + cardW - pad
    let y = cardY + (tall ? 150 : 120)

    ctx.textAlign = "left"
    ctx.textBaseline = "alphabetic"
    ctx.fillStyle = t.soft
    ctx.font = `700 ${tall ? 38 : 32}px ${t.hand}`
    ctx.fillText("Dura", x, y - 58)
    ctx.textAlign = "right"
    ctx.fillText(card.label || "", right, y - 58)
    ctx.textAlign = "left"

    const amounts = card.cash_in !== undefined
    const headline = amounts ? (card.spent || "") : `${card.spent_share ?? 0}%`
    const caption = amounts ? "spent this period"
      : (card.kind === "year" ? "of what came in, spent" : "of the month's budget, spent")

    ctx.fillStyle = t.ink
    ctx.font = `800 ${tall ? 128 : 104}px ${t.ui}`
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
      ctx.setLineDash([ 8, 8 ])
      ctx.beginPath()
      ctx.moveTo(x, y - 30)
      ctx.lineTo(right, y - 30)
      ctx.stroke()
      ctx.setLineDash([])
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
      ctx.font = `700 ${tall ? 34 : 30}px ${t.hand}`
      ctx.fillText("Where it went", x, y)
      y += tall ? 58 : 46
      top.forEach((row) => {
        ctx.fillStyle = t.ink
        ctx.font = `700 ${tall ? 32 : 28}px ${t.ui}`
        ctx.fillText(row.name, x, y)
        ctx.textAlign = "right"
        ctx.fillStyle = t.soft
        ctx.fillText(row.spent ? `${row.spent} · ${row.share}%` : `${row.share}%`, right, y)
        ctx.textAlign = "left"
        ctx.fillStyle = t.line
        roundRect(ctx, x, y + 14, right - x, 12, 6)
        ctx.fill()
        ctx.fillStyle = t.kraftD
        roundRect(ctx, x, y + 14, Math.max(12, (right - x) * Math.min(row.share, 100) / 100), 12, 6)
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
      ctx.font = `700 ${tall ? 34 : 30}px ${t.hand}`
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
      ctx.font = `700 ${tall ? 34 : 30}px ${t.hand}`
      ctx.fillText(card.household, W / 2, cardY + cardH - 38)
    }
    ctx.textAlign = "left"
  }

  table(ctx, W, H, t) {
    ctx.fillStyle = t.table
    ctx.fillRect(0, 0, W, H)
    ctx.fillStyle = t.line
    for (let gx = 6; gx < W; gx += 12) {
      for (let gy = 6; gy < H; gy += 12) {
        ctx.beginPath()
        ctx.arc(gx, gy, 1.4, 0, Math.PI * 2)
        ctx.fill()
      }
    }
  }

  paper(ctx, x, y, w, h, t) {
    ctx.save()
    ctx.shadowColor = "rgba(70,40,15,.35)"
    ctx.shadowBlur = 40
    ctx.shadowOffsetY = 18
    ctx.fillStyle = t.paper
    roundRect(ctx, x, y, w, h, 30)
    ctx.fill()
    ctx.restore()

    ctx.save()
    roundRect(ctx, x, y, w, h, 30)
    ctx.clip()
    ctx.globalAlpha = 0.5
    ctx.strokeStyle = t.line
    ctx.lineWidth = 2
    for (let line = y + 70; line < y + h; line += 58) {
      ctx.beginPath()
      ctx.moveTo(x, line)
      ctx.lineTo(x + w, line)
      ctx.stroke()
    }
    ctx.restore()
  }

  tape(ctx, cx, y, t) {
    ctx.save()
    ctx.translate(cx, y)
    ctx.rotate(-0.035)
    ctx.fillStyle = t.tape
    ctx.fillRect(-120, -26, 240, 52)
    ctx.restore()
  }

  stampTile(ctx, x, y, size, t, stamp) {
    ctx.save()
    ctx.fillStyle = t.paper
    roundRect(ctx, x, y, size, size, 8)
    ctx.fill()
    ctx.strokeStyle = t.kraftD
    ctx.lineWidth = 2
    roundRect(ctx, x + 8, y + 8, size - 16, size - 16, 4)
    ctx.stroke()

    // Perforation: punch the paper colour along every edge.
    ctx.fillStyle = t.paper
    for (let edge = 10; edge < size; edge += 18) {
      [ [ x + edge, y ], [ x + edge, y + size ], [ x, y + edge ], [ x + size, y + edge ] ].forEach(([ px, py ]) => {
        ctx.beginPath()
        ctx.arc(px, py, 5, 0, Math.PI * 2)
        ctx.fill()
      })
    }

    ctx.textAlign = "center"
    ctx.fillStyle = t.ink
    ctx.font = `400 ${size * 0.34}px ${t.ui}`
    ctx.fillText(stamp.emoji || "🎟️", x + size / 2, y + size * 0.48)
    ctx.fillStyle = t.soft
    ctx.font = `700 ${size * 0.11}px ${t.hand}`
    this.wrap(ctx, stamp.name || "", x + size / 2, y + size * 0.68, size - 22, size * 0.13, 2)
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
