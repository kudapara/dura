import os
s, R, asc, cut, gap, rgap = 36, 50, 50, 28, 12, 4
r = R - s
def ring(x):
    cx = x + 50
    return (f"M{x},50a{R},{R} 0 1 1 {2*R},0a{R},{R} 0 1 1 -{2*R},0Z"
            f"M{cx-r},50a{r},{r} 0 1 0 {2*r},0a{r},{r} 0 1 0 -{2*r},0Z")
x = 0; d = []
d.append(ring(x) + f"M{x+100-s},{-asc+cut}L{x+100},{-asc}V100H{x+100-s}Z")
x += 100 + gap
d.append(f"M{x},0H{x+s}V50A{r},{r} 0 0 0 {x+100-s},50V0H{x+100}V100H{x+50}A{R},{R} 0 0 1 {x},50Z")
x += 100 + gap
d.append(f"M{x},0H{x+64}V{s}H{x+50}A{r},{r} 0 0 0 {x+s},50V100H{x}Z")
x += 64 + rgap
d.append(ring(x) + f"M{x+100-s},0H{x+100}V100H{x+100-s}Z")
W = x + 100
WORD = "".join(d)
# mark in a 100x100 box: thatched cone roof over a round-bottomed store
MARK_ROOF = "M50 9 L91 41 H9Z"
MARK_BODY = "M20 56H80V80a14 14 0 0 1-14 14H34a14 14 0 0 1-14-14Z"
def mark(tx=0, ty=0, sc=1, fill="currentColor"):
    return (f'<g transform="translate({tx} {ty}) scale({sc})" fill="{fill}" stroke="{fill}">'
            f'<path d="{MARK_ROOF}" stroke-width="10" stroke-linejoin="round"/><path d="{MARK_BODY}" stroke="none"/></g>')
out = "out"; os.makedirs(out, exist_ok=True)
def w(name, body): open(f"{out}/{name}", "w").write(body + "\n")
w("dura-wordmark.svg", f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 {-asc} {W} {100+asc}" role="img" aria-label="Dura"><path fill="currentColor" d="{WORD}"/></svg>')
w("dura-mark.svg", f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 100 100" role="img" aria-label="Dura">{mark()}</svg>')
# lockup: mark sits on the baseline, as tall as the d
H = 100 + asc; sc = 0.86 * H / 90.0  # mark art spans y 4..94
LW = 100*sc + 34 + W
w("dura-lockup.svg", f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 {-asc} {LW:.1f} {H}" role="img" aria-label="Dura">{mark(0, 100 - 94*sc, sc)}<path fill="currentColor" transform="translate({100*sc+34:.1f} 0)" d="{WORD}"/></svg>')
def icon(bg, fg, rx, pad):
    sc = (512 - 2*pad) / 100
    return f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 512 512"><rect width="512" height="512" rx="{rx}" fill="{bg}"/>{mark(pad, pad, sc, fg)}</svg>'
w("icon.svg", icon("#FFC21A", "#15120E", 112, 96))
w("icon-maskable.svg", icon("#FFC21A", "#15120E", 0, 136))
w("icon-mono.svg", icon("#15120E", "#F7F3EA", 112, 96))
print(W, LW)
