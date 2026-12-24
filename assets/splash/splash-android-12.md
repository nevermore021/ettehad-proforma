# Splash screen — Android 12+ notes & legacy recipe

Files in this folder:

| File | Size | Mode | What it is |
|---|---|---|---|
| `splash-android-12.png` | 1152 × 1152 | RGBA | Android 12+ splash **icon drawable**: 288 dp canvas @ 4×, transparent, badge **600 px (150 dp)** centred. Opaque bbox 276–875; canvas corners transparent |
| `splash-android-12-preview.png` | 1080 × 1920 | RGB | Mock-up of the Android 12+ look (solid `#06142E` + glow + the 288 dp icon centred). **Documentation only** — not a runtime asset |
| `splash-background.png` | 1080 × 1920 | RGB | Legacy full-screen background: deep navy gradient, cool blue core glow, faint pipe-section rings, gold arcs/swoosh, sparse bokeh. No text |
| `splash-logo.png` | 768 × 768 | RGBA | Legacy foreground logo: badge 720 px centred, 24 px transparent margin; opaque bbox 24–743. No plate needed |
| `../android/values/ic_launcher_background.xml` | — | XML | Defines `splash_background` and `ic_launcher_background` = `#06142E` |

Brand colours for the splash: background **`#06142E`** (deep navy), accents gold `#E8BC68`, blue
`#2780DC`. The logo itself supplies all typography.

> The Flutter Android template currently ships white `LaunchTheme` backgrounds
> (`res/drawable/launch_background.xml` and `res/drawable-v21/launch_background.xml`). Replace those
> and/or add the Android 12 attributes below when wiring the splash into the app. Nothing in `app/`
> was modified by this asset pack.

---

## A. Android 12+ (SplashScreen API)

**How it works:** on Android 12+, the system draws the splash itself — a **solid window background**
plus a **centred app icon** in a 288 dp container whose visible area is the inner 192 dp circle.
A full-screen custom background image is *not* supported on 12+; only an icon drawable and a
background colour (plus optional icon background colour and exit animation). That is why this pack
provides a padded, transparent 288 dp icon canvas instead of trying to reuse the 1080 × 1920
background. The legacy artwork is automatically bypassed on 12+ when these theme attributes are set.

### Option A (recommended): explicit icon drawable

1. Copy `splash-android-12.png` to the app's Android resources as
   **`app/android/app/src/main/res/drawable-nodpi/splash_android_12.png`**
   (lowercase + underscores — Android resource names may not contain `-` or uppercase).
   Keep the full 1152 px transparent canvas; do **not** trim it to the badge.
2. Copy/merge `android/values/ic_launcher_background.xml` (provides `splash_background` + `ic_launcher_background` = `#06142E`).
3. Add a v31-only theme override so pre-12 devices keep their existing `LaunchTheme`:

`app/android/app/src/main/res/values-v31/styles.xml`

```xml
<?xml version="1.0" encoding="utf-8"?>
<resources>
    <!-- Android 12+ splash: solid brand navy + padded 288 dp icon (badge 150 dp inside 192 dp circle). -->
    <style name="LaunchTheme" parent="@android:style/Theme.Light.NoTitleBar">
        <item name="android:windowSplashScreenBackground">@color/splash_background</item>
        <item name="android:windowSplashScreenAnimatedIcon">@drawable/splash_android_12</item>
        <item name="android:windowBackground">@drawable/launch_background</item>
    </style>
</resources>
```

Notes:

- `windowSplashScreenBackground` must resolve to a **colour** (`@color/splash_background` → `#06142E`).
- Do **not** set `windowSplashScreenIconBackgroundColor`: this drawable already carries its own navy
  plate; adding an icon background would draw an extra circle behind it.
- `windowSplashScreenAnimationDuration` can be added (0–1000 ms) if you want a specific exit-animation
  duration; the default is fine.
- Keep the normal `values/styles.xml` (`LaunchTheme`) as-is for API < 31; it continues to use
  `@drawable/launch_background` (section B).
- After the splash, Flutter takes over. Set the root `Scaffold`/`MaterialApp` background to
  `#06142E` so the transition from the system splash has no white flash.

### Option B: let the system use the adaptive launcher icon

If you do **not** set `windowSplashScreenAnimatedIcon`, Android 12+ uses the app icon
(`android:icon="@mipmap/ic_launcher"` → our adaptive icon). That is perfectly valid: the 63 dp badge
renders in the splash icon's visible circle, showing the lockup intact (see the Circle tile in
`preview/adaptive-icon-preview.png`). It is slightly smaller than Option A's 150 dp badge inside a
192 dp circle. Option A gives a more generous, explicitly padded presentation and is what the
`splash-android-12-preview.png` mock shows.

### What the mock shows

`splash-android-12-preview.png` (1080 × 1920): solid `#06142E` field with a faint cool glow, and the
288 dp icon canvas centred (icon drawn at 1152 px on the 1080 px-wide mock, so the badge appears
~600 px wide, ~ 150 dp). This is illustrative only.

### Sizing maths (for reference)

- Canvas 1152 px = 288 dp @ xxxhdpi (4×).
- Visible inner circle = 192 dp = 768 px diameter → radius 384 px.
- Badge = 600 px (150 dp) square, rounded corners r ≈ 20 %; its circumradius is
  0.616 × 600 ≈ 370 px < 384 px → the **entire badge** (all text, emblem and rim) fits inside the
  inner circle with ~14 px to spare at the diagonal. Nothing is clipped.

---

## B. Android 11 and below (legacy `windowBackground`)

Pre-12 Android shows the `android:windowBackground` of `LaunchTheme` while the app starts. The
template uses a white `layer-list`; replace it with the navy splash artwork.

1. Copy the images (lowercase, underscore):
   - **`res/drawable-nodpi/splash_background.png`** ← `splash/splash-background.png`
     (`nodpi` = no density scaling; drawn at 1080 × 1920 px and stretched to fill the window)
   - **`res/drawable-xxhdpi/splash_logo.png`** ← `splash/splash-logo.png`
     (768 px at xxhdpi = **256 dp**; Android scales it by density so the logo is 256 dp on every
     device ≈ 62–71 % of a typical 360–411 dp screen width — no need for `nodpi` here)
2. Merge `android/values/ic_launcher_background.xml` for `@color/splash_background` (`#06142E`).
3. Replace **both** `res/drawable/launch_background.xml` and `res/drawable-v21/launch_background.xml`
   with the same `layer-list` (the v21 copy overrides the base one on API 21+; if you leave the
   white v21 file in place it will win on every real device):

`app/android/app/src/main/res/drawable/launch_background.xml` and `…/drawable-v21/launch_background.xml`

```xml
<?xml version="1.0" encoding="utf-8"?>
<layer-list xmlns:android="http://schemas.android.com/apk/res/android">
    <!-- 1) solid brand navy under everything (also fills any odd aspect ratio) -->
    <item android:drawable="@color/splash_background" />
    <!-- 2) 1080x1920 gradient artwork, stretched to the window -->
    <item>
        <bitmap
            android:gravity="fill"
            android:src="@drawable/splash_background" />
    </item>
    <!-- 3) centred badge lockup (768 px asset in drawable-xxhdpi = 256 dp) -->
    <item>
        <bitmap
            android:gravity="center"
            android:src="@drawable/splash_logo" />
    </item>
</layer-list>
```

Notes:

- `splash_background.png` is an abstract gradient: stretching it with `gravity="fill"` on tall
  (20:9 / 21:9) or short screens is visually harmless; the centred logo is never stretched.
- `splash_logo.png` has transparent corners, so the rings/glow show around the badge.
- Keep `NormalTheme` unchanged. Keep the solid `@color/splash_background` layer in the list so there
  is never a white flash if the bitmap is still decoding.
- Android 12+ ignores this layered background once the v31 theme is applied (section A); without
  section A it shows the system splash (window background + app icon) on 12+, and the legacy
  artwork remains for 11 and below.
- Set the Flutter root background to `#06142E` to avoid a white flash between the launch window
  and the first Flutter frame.

---

## C. Quick checklist

- [ ] `res/drawable-nodpi/splash_background.png` (1080 × 1920) — legacy only
- [ ] `res/drawable-xxhdpi/splash_logo.png` (768 × 768)
- [ ] `res/drawable-nodpi/splash_android_12.png` (1152 × 1152, padded 288 dp canvas) — Android 12+
- [ ] `res/values/ic_launcher_background.xml` merged (`splash_background`, `ic_launcher_background`)
- [ ] `res/drawable{,-v21}/launch_background.xml` replaced with the navy layer-list
- [ ] `res/values-v31/styles.xml` adds `windowSplashScreenBackground` + `windowSplashScreenAnimatedIcon`
- [ ] Flutter root/Scaffold background `#06142E`
- [ ] Smoke-test on an Android 11 (or lower) emulator **and** an Android 12+ emulator
