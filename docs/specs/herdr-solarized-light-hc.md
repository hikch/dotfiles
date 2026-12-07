# SPEC: Herdr theme "solarized-light-hc" (Solarized Light, higher contrast)

## Purpose

Herdr's default theme is dark (graphite). Vim's `colorscheme solarized`
(2011 altercation version, 16-colour mode) relies on the terminal palette
being Solarized and on the terminal reporting its background, as the iTerm
"Solarized Light" profile did. A Herdr theme with the Solarized Light palette
restores that look. The owner finds stock Solarized too low in contrast, so
the palette is darkened while keeping Solarized's warm cream background and
hues.

## Scope (files)

- `home/.config/herdr-app/themes/solarized-light-hc.json` (new)
- `home/PARTIAL_LINKS` (add `.config/herdr-app/themes/solarized-light-hc.json`
  next to the existing herdr-app entry; `~/.config/herdr-app` and its
  `themes/` stay real directories because the app writes there)

## Format (Herdr)

```json
{ "background": "#rrggbb", "foreground": "#rrggbb", "selection": "#rrggbb",
  "cursor": "#rrggbb", "ansi": [16 colours] }
```

All values lower-case `#rrggbb`. No `colors` key.

## Palette roles (Solarized, iTerm "Solarized Light" mapping)

| ANSI | Solarized | Stock | Role in vim light mode |
|---|---|---|---|
| 0 | base02 | #073642 | (dark; rarely shown) |
| 1 | red | #dc322f | errors |
| 2 | green | #859900 | statements |
| 3 | yellow | #b58900 | types |
| 4 | blue | #268bd2 | identifiers |
| 5 | magenta | #d33682 | |
| 6 | cyan | #2aa198 | strings/constants |
| 7 | base2 | #eee8d5 | cursor line, status line background |
| 8 | base03 | #002b36 | (dark) |
| 9 | orange | #cb4b16 | preproc/special |
| 10 | base01 | #586e75 | emphasized text |
| 11 | base00 | #657b83 | body text |
| 12 | base0 | #839496 | |
| 13 | violet | #6c71c4 | |
| 14 | base1 | #93a1a1 | comments, line numbers |
| 15 | base3 | #fdf6e3 | background |

## Requirements

Contrast = WCAG 2 contrast ratio against `background`.

1. `background` = ANSI 15 = `#fdf6e3` (unchanged, warm cream).
2. `foreground` = ANSI 11; contrast ≥ 6.0.
3. ANSI 10 contrast ≥ 7.0 and darker (lower relative luminance) than ANSI 11.
4. ANSI 12 contrast ≥ 4.5 and lighter than ANSI 11.
5. ANSI 14 (comments) contrast ≥ 3.8 and lighter than ANSI 12.
6. Accents 1, 2, 3, 4, 5, 6, 9, 13: contrast ≥ 4.0 each; hue within ±15°
   of the stock colour (HSL hue); obviously the same colour family.
7. ANSI 0 and 8: keep stock values (#073642, #002b36).
8. ANSI 7 (`base2`): background-ish, contrast ≤ 1.3, slightly darker than
   ANSI 15 (stock #eee8d5 acceptable). ANSI 11 on ANSI 7 must still be
   ≥ 5.2 (status line / cursor line text).
9. `selection`: visibly distinct from background (contrast 1.2–1.6);
   `foreground` on `selection` ≥ 5.0.
10. `cursor` = `foreground`.

## Revision

2026-12-07: first version (7.0 / 8.0 / 5.0 / 4.5 / 4.5) felt slightly too
strong; targets lowered roughly halfway toward stock Solarized.

## Acceptance

- A Python script (stdlib only; not committed) prints every ratio above and
  all checks pass; the Chief reruns its own check.
- `HOME=$(mktemp -d) make -C home deploy` links
  `$HOME/.config/herdr-app/themes/solarized-light-hc.json` to the repo file,
  with `programs.json` still linked.
- Manual (Chief/owner, after merge): Herdr set to this theme; vim shows
  Solarized Light colours and readable comments.
