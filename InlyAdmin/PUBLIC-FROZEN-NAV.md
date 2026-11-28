# Public nav rebuild, frozen for Inly Admin (19 Nov 2026)

Ry, 19 Nov 2026 4:37 PM: "fix bugs in public app only", "always". The nav rebuild (small tab bar, hold menus,
floating chat bar, Daily pager, swipe-back and LUV header fixes) changed these shared files in ../../../InlyHub.
Inly Admin keeps compiling the versions from before that work, which are these copies. The project excludes the
changed public files from the InlyAdmin target (membership exceptions), and InlyMiniTabBar.swift / TabHoldMenu.swift.
To let Admin follow the public app again: delete this folder and remove those exceptions.
