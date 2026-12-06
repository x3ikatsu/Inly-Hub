# Public Hub native-feel navigation plan

Base head: `73602e3ad65bccb2b64e1be22375e9c724541d7f` (`cursor/hub-si-header-fix`, PR 21 — Maps footer + saved-places follow-ups).  
This branch (`cursor/hub-native-nav`) is stacked on that head. It never modifies `cursor/hub-si-header-fix`.  
Scope: public Hub only. Admin’s `TabView` and Admin code paths stay the same (gated with `#if INLY_ADMIN`; no `#if` inside argument lists). No edits to `PublicFrozenNav-20261119`.  
Tint: `#690008` is the only red. Logo marks are never redrawn. Share, Notify and Buy stay hidden until they work. LUV and H3r ship with what is already in the app: no server.

---

## Status (this PR)

### Done

1. **One content tree in public Hub.** Shipping public path is `InlyTabShell.publicShell`: a single `content()` driven by `model.tab`, plus the floating pill. The hidden three-page `TabView` is gone on that path, so the highlighted tab can never disagree with the page. DEBUG `-inlySystemTabBar YES` still uses the old `TabView` rollback. Admin is unchanged.

2. **Taps and LUV long-press.** A short tap always switches via `select()`. A re-tap of the current tab calls `retapCurrentTab()` (pop overlays / LUV rooms, scroll to top). It never opens a popup. The late-hold fallback that turned taps into holds is Admin-only now. Public hold delay is 0.45 s and only LUV holds: heavy haptic on open (`.holdRecognized`), light haptic on pick (`.pickCommit`), both through `HubHaptics`. The menu is Collections, Lookbook and Drops. The LUV slot shows the picked `LuvGlyph` instead of always `Image("LuvTab")`. Home and H3r have no hold menu in public.

3. **Profile menu and H3r world marks.** The Home profile card (Memory, About, Settings) is an in-screen profile button on Home (`home.profile`) that presents the existing `ProfilePopoverCard` in a system sheet (`ProfileMenuSheet`). The H3r world marks (they do switch worlds and play the splash) moved onto `herPage` as logos-only controls with VoiceOver names and id `her.wing.switch`. Admin still opens the profile card by holding Home.

4. **X-like floating pill (Ry, 29 Nov 2026, 11:58 ET).** The public bar matches the look and feel of X’s new iOS nav bar (reference only: `/workspace/inly/hub/refs/x-navbar/` and `/workspace/ry-videos/x-nav-reference.mp4`; the feed in that clip is another studio’s game and is not used).
   - Single floating pill, inset 18 pt left/right and 16 pt above the home indicator; fully rounded ends (`Capsule`); height 54 pt.
   - Material: iOS glass effect (`.glassEffect(.regular, in: Capsule())`) over `.ultraThinMaterial` in a forced dark color scheme, plus a faint hairline. Dark glass, not light. Content can scroll and blur underneath.
   - **Hide on scroll (Ry, 29 Nov 2026, 12:56 ET):** the public pill slides down and fades with `HubTheme.spring` after a downward scroll past a small threshold (offset ≥ 12 pt and delta > 6). It reappears immediately (same spring, no delay) on any scroll up, at the top of the content, on a tab switch, and on a re-tap scroll-to-top. It stays visible during the LUV long-press menu and while VoiceOver is running. `dockClearance` does not change when the bar hides, so the feed does not jump. Admin is unchanged (still shrinks to the 48 pt circle via `barMini`).
   - Icons only, no labels. Medium-weight marks. Selected = solid/filled white (Home uses `house.fill`); unselected = outline or the same official mark, dimmed (`house` for Home; LUV and H3r marks as-is). No selection pill, underline, red tint or glow on the bar.
   - Logo marks are exactly as-is, never redrawn.
   - Tab switch is immediate, with a light haptic via `HubHaptics.select()`.
   - X’s refresh “Undo” morph that splits the pill is **not** shipped. Hub has no working Undo action to attach it to, so it would be a fake control.

5. **App icon.** The 1024 default, dark and tinted Hub slots are rebuilt from `InlyLogo.imageset/InlyLogo.png`’s exact 768 alpha, recoloured to `#690008`, composited on opaque `#000000`, no scaling, glow or redraw. Admin and widget icons are untouched.

### Deferred (inventory items 2–8)

These stay follow-ups; they are not in this PR.

2. **Chat overlay.** `CompanionView` is still a `ZStack` overlay with `InlyPan`, not a push or a system sheet. Public chat remains gated off (`INLY_ZOEY_CHAT`).
3. **Custom back button / `CompanionPopGesture`.** Still hidden system back + `InlyBackButton` + pop-gesture hook. Public back should later be the system button tinted `#690008`.
4. **Hidden navigation bar / hard-coded LUV title.** LUV still draws its own 17 pt title at 69.5 pt from the top.
5. **Remaining tint inconsistency.** Places that are not `#690008` or that force white on nav chrome stay for a later sweep, except the public tab bar, which now uses white/dimmed marks on dark glass (no red selected tint, per the X-bar brief).
6. **Other custom gestures** (feed pans, etc.) not required to fix the tab bar.
7. **System-bar DEBUG path** (`-inlySystemTabBar YES`) is kept as a rollback, not the shipping UI.
8. **Wanhope preview bundling** waits on the preview file. In-app until (and possibly after) a server exists.

---

## Inventory notes (why the tab bar was wrong)

Ry’s first nav video is about the bottom floating tab bar. Three taps, three wrong results:

1. Tapping Home while already on Home opened the profile card.
2. The first tap on H3r switched the page; a second tap opened the two-icon world card.
3. Tapping LUV turned the mark red and opened Collections / Lookbook / Drops, but the page could stay on H3r’s black screen.

Causes, now addressed in this PR:

- Two sources of truth: `HubModel.tab` (custom bar) vs a hidden `TabView` selection. `page(_:)` showed `HubTheme.bg` when they disagreed, and the public selection binding swallowed `TabView` writes.
- `choose(_:)` no-op’d a re-tap. A 0.3 s hold plus a late-hold on touch timestamps mis-read ordinary taps as holds.
- Hold menus and the profile card sat in the parent `ZStack`, so they could appear over a blank page.

Admin already uses a real `TabView` and keeps its holds, late-hold, shrink-on-scroll and 162×48 capsule.

---

## App icon (done)

- **Before:** `InlyHub/Assets.xcassets/AppIcon.appiconset/{AppIcon,AppIcon-dark,AppIcon-tinted}.png` — dim drawn X on black (shipping at PR 21 head `73602e3`). Local copies: `/workspace/hub-native-nav/artifacts/AppIcon-before.png` (and `-dark-before`, `-tinted-before`).
- **After:** the same three slots, identical 1024×1024 RGB PNG. Built from the repo imageset logo’s exact alpha, RGB `#690008` (105, 0, 8) composited on `#000000`. At max alpha 213 the core is (88, 0, 7). SHA-256 of the after file: `7f2000fe07d9d2f0617b80126df99f5a7d13a9be32b7802493aac4151493a226`. Local copy: `/workspace/hub-native-nav/artifacts/AppIcon-after-690008.png`.
- Admin app icons and widget icons are not changed.
