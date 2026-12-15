// Haptics (BRAND.md, Sound): navigator.vibrate where it exists (Android
// Chrome), silent elsewhere (iOS Safari has no API). They follow the sound
// preference, not the motion one: a buzz is feedback, not movement.
import { soundEnabled, resolve } from "lib/sound"

export const PATTERNS = {
  tap: 8,
  success: [ 10, 40, 10 ],
  nope: 24
}

// Which pattern each sound cue carries.
const FOR_CUE = {
  tap: "tap",
  drop: "success",
  spend: "success",
  move: "success",
  settle: "success",
  save: "success",
  goal: "success",
  nope: "nope"
}

let last = 0

export function haptic(name) {
  const pattern = PATTERNS[name] ?? PATTERNS[FOR_CUE[resolve(name)]]
  if (pattern === undefined || !soundEnabled() || !("vibrate" in navigator)) return false
  // The API needs a recent user activation; without one Chrome logs and drops it.
  if (navigator.userActivation && !navigator.userActivation.hasBeenActive) return false
  const now = performance.now()
  if (now - last < 50) return false
  last = now
  try { return navigator.vibrate(pattern) } catch (e) { return false }
}
