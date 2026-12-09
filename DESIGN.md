design
# Sypha Sync — UI Design Specification
 
Derived from product screenshot: **All calls** view (empty state), light theme.
 
## 1. Product summary
 
Sypha Sync is a desktop call-recording and meeting-intelligence app. The screen shows the main application shell: a persistent left navigation sidebar, a top toolbar, an empty-state content canvas, and a global assistant input docked at the bottom of the content area.
 
Core surfaces in navigation: **Home**, **All calls**, **Insights**, **Knowledge base**, **Settings**, **Web dashboard**. Primary user journey: record from the pill, join a calendar meeting, or import an existing call; calls then appear in **All calls** and feed Insights/Knowledge base. An embedded assistant ("Ask") is available everywhere.
 
## 2. App shell / layout
 
| Region | Position | Approx. size | Contents |
|---|---|---|---|
| Sidebar | Left, full height | 256 px | Brand, primary CTA, nav list, account chip |
| Top bar | Top of main column | 56–64 px | History nav, page title, search, Ask, theme toggle |
| Content | Below top bar | fluid | Route content / empty state |
| Command bar | Bottom-center of content | 48–56 px tall, max-width ~640 px | Assistant input + send |
 
## 3. Design tokens
 
### Colors (sampled approximations)
 
| Token | Value | Usage |
|---|---|---|
| `--primary` | `#4C5BD4` (indigo-blue) | Primary buttons, send button, accents, assistant sparkle |
| `--primary-hover` | `#3F4EC0` | Button hover/active |
| `--bg` / `--surface` | `#FFFFFF` | App background, sidebar, cards |
| `--surface-muted` | `#F1F2F6` | Active nav item, kbd chips, icon-button hover |
| `--border` | `#E4E6EB` | Dividers, input borders, logo tile |
| `--text-primary` | `#16181D` | Headings, nav labels |
| `--text-secondary` | `#5F6673` | Body copy, emails, placeholders |
| `--text-disabled` | `#B9BDC6` | Disabled history arrow |
 
### Typography
 
- **UI sans** (Inter/system): 12 px captions, 13–14 px body/nav, 16 px semibold brand.
- **Display serif** (editorial, Fraunces/Tiempos-like): empty-state heading, ~30 px, medium weight — the single serif accent in an otherwise sans UI.
- **Mono** ~11 px inside kbd shortcut chips (`Ctrl+K`), muted fill, 4–6 px radius.
 
### Shape & spacing
 
- Radius: 8 px buttons/inputs, 10–12 px cards/command bar/logo tile, full round avatar.
- 4 px base grid; sidebar padding 16 px; nav row height ~40 px; button heights 36–40 px.
- Icons: 16–20 px outline style (Lucide-like, ~1.5 px stroke).
 
## 4. Components
 
### 4.1 Sidebar
 
- **Header:** panel-collapse toggle icon at top-right of the sidebar column.
- **Brand row:** stacked-layers logomark + "Sypha Sync" (16 px, semibold).
- **Primary CTA:** full-width "Start recording" button — primary fill, white text, mic icon.
- **Nav list** (14 px, medium; icons left, 8 px gap):
  - Home (house)
  - All calls (list/call icon) — **active**: muted fill background, darker text
  - Insights (bar chart)
  - Knowledge base (open book)
  - Settings (sun/gear)
  - Web dashboard (external-link)
- **Footer account chip:** circular avatar with initial "S", name "Sync Admin" (14 px medium), email "admin@sypha.ai" (12 px secondary), up/down chevron for account menu.
 
### 4.2 Top bar
 
- **History nav:** two ghost square icon buttons (chevron-left enabled, chevron-right disabled at reduced opacity).
- **Page indicator:** icon + "All calls" (14–15 px, medium).
- **Right cluster:**
  - Search field (~300 px): magnifier icon, placeholder "Search calls", trailing kbd chip `Ctrl+K`.
  - "Ask" ghost button with sparkle icon.
  - Theme toggle icon button (moon) — dark mode available.
 
### 4.3 Empty state (All calls)
 
Centered column, max-width ~480 px, generous vertical rhythm:
 
1. **Logo tile:** 64 px rounded square, 1 px border, logomark centered.
2. **Heading (serif):** "Your first call will show up here".
3. **Body (14 px, secondary, centered):** "Start recording from the pill, join a calendar meeting, or import a call you already have."
4. **Action row** (8 px gap):
   - Primary: "Start recording" + mic icon.
   - Secondary: "Import a call" + upload icon (outline style).
 
### 4.4 Assistant command bar
 
Bottom-docked, centered, rounded (10–12 px), white fill, 1 px border, subtle shadow:
 
- Leading sparkle icon in primary color.
- Placeholder: "Ask Sypha Sync, or tell it what to do".
- Trailing keyboard-shortcut chip + square send button (primary fill, up-arrow icon, 8 px radius).
 
### 4.5 Buttons
 
| Variant | Style |
|---|---|
| Primary | Primary fill, white label + icon, 8 px radius, hover darkens |
| Secondary | White fill, 1 px border, dark label + icon |
| Ghost / icon-only | Transparent, muted-fill hover; `aria-label` required |
 
## 5. States & behavior
 
- **Theme:** light shown; moon toggle switches to dark (tokens invert, primary unchanged).
- **Keyboard:** `Ctrl+K` focuses search; assistant bar has its own shortcut chip; send button submits.
- **Navigation:** active route gets muted-fill highlight in sidebar; history arrows enable/disable with stack state.
- **Empty state:** replaced by the call list once recordings/imports exist; "All calls" search filters the list.
 
## 6. Accessibility notes
 
- Maintain ≥4.5:1 contrast for text on fills; focus-visible ring (primary @ ~40 %) on all interactive elements.
- Icon-only buttons (sidebar toggle, theme, send) need accessible names.
- Kbd chips expose shortcuts without color-only meaning; active nav uses both fill and text-weight contrast.