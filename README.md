# a11y-runner-probe

A small public probe: can an automated job start VoiceOver on GitHub-hosted macOS runners (macos-15 and macos-26), move it through a native app (TextEdit), and read back what it says as text?

Two arms: Guidepup's VoiceOver driver, and raw osascript to VoiceOver. Results are in each run's log ("VERDICT" line) and uploaded artifacts.

Contains no application code. Part of agent-driven accessibility testing for native Mac apps.

## settings-blue

A second, unrelated probe (`settings-blue/`, workflow `settings-blue.yml`): on macos-15 and macos-26, does SwiftUI's `.tint(color)` change the ON track colour of a `Toggle` with `.toggleStyle(.switch)`, and does the deprecated `SwitchToggleStyle(tint:)`? Public reports say macOS 26.0/26.1 ignores `.tint` on switches.

A small window shows a default switch, a `.tint(#0071EB)` switch, a `SwitchToggleStyle(tint:)` switch, flat patches of #0071EB, `Color.accentColor` and `controlAccentColor`, and an off switch. It runs three times: default (Multicolour) accent, orange accent written to the global domain, and orange as a per-process argument (`-AppleAccentColor 1`). Each run is captured key and not key, with `screencapture -l` and inside the probe (`CGWindowListCreateImage`, `cacheDisplay`); every PNG name says its method. `analyze.py` (standard library only) prints the colours and a `VERDICT` line per capture: TINT-APPLIES, TINT-IGNORED, UNDECIDABLE (the default blue is too close to #0071EB to tell; the orange arms decide) or UNCLEAR. Artifact: `settings-blue-<os>`.
