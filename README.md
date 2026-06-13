<div align="center">

<a href="https://optionos.app"><img src="assets/optionos-icon.png" width="96" height="96" alt="optionOS"></a>

# SourceMap

### ⌥I visual inspector for your own Mac app

**Part of [optionOS](https://optionos.app)** — Your AI sees what you see.

<img src="assets/inspector-overlay.png" width="720" alt="SourceMap inspecting a live window">

</div>

Tag your SwiftUI views, press **⌥I**, and every component is outlined with its name and `file:line`.
Hover walks the hit-chain, **⌥scroll** dives into nested depth, **⌥C** copies `name — file:line` —
paste it straight into your editor or hand it to an AI agent so it sees exactly the component you mean.

## Install (3 lines)

```swift
// Package.swift
.package(url: "https://github.com/yemreak/SourceMapSDK", branch: "main")
```

```swift
import SourceMap

ContentView()
    .sourceMapHost("MyApp")          // 1 · window root: coordinate space + canvas + HUD routing
// MyAppApp.init / applicationDidFinishLaunching:
SourceMapHostKit.install()           // 2 · ⌥I cycle (off → hover → showAll) + ⌥C copy
```

```swift
CartView().sourceMap("cart")         // 3 · tag any view (repeat per component)
```

## What you get

- **hover mode** — colored border on the component chain under the mouse, info in a bottom HUD
  (or your own bar: embed `InspectionLegend()` and pass `hasLegend: true` to the host)
- **showAll mode** — every tagged view labeled at once (inventory view)
- **⌥scroll** — walk nested components under the cursor (innermost → outermost)
- **⌥C** — copies `MyApp.cart — CartView.swift:42`
- **zero dependencies** — SwiftUI/AppKit only
