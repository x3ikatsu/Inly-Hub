// Inly, LUV, H3r, BLOODBOOK, Steady and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Inly Admin: Ry's private build. Not for the App Store, TestFlight or any public download.
//
// Inly Admin mirrors the public app: the InlyAdmin target compiles the public sources in
// ../../InlyHub (and ../../Shared) directly, with INLY_ADMIN defined. Everything in this folder is
// admin-only and is never part of the public InlyHub target. The one hook into the shared code is
// the `#if INLY_ADMIN` blocks in InlyHub/Hub/HubRootView.swift (SI · Admin chip) and InlyHub/Hub/LaunchView.swift
// (no walkthrough; intro, then AdminSignInView), which are compiled out of the public app.

#if !INLY_ADMIN
#error("InlyAdmin/ code is admin-only: it must be built by the InlyAdmin target with INLY_ADMIN defined.")
#endif

import SwiftUI

/// Puts the Inly SI · Admin chip over the public hub (top-left), only while the home feed is showing,
/// so it never covers a pane's close button (Settings, Profile, About) or the companion.
/// The entry (and its launch dashboard cover) stays mounted even when the chip is hidden, so Admin
/// can open on the dashboard first and the cover is not torn down when Home is not on screen.
struct InlyAdminOverlay: ViewModifier {
    var visible: Bool
    func body(content: Content) -> some View {
        content.overlay(alignment: .topLeading) {
            AdminPipelineEntry()
                // Centered on the same line as the home logo (InlyHeaderLayout).
                .frame(height: InlyHeaderLayout.markHeight)
                .padding(.leading, 16)
                .padding(.top, InlyHeaderLayout.rowTop)
                .opacity(visible ? 1 : 0)
                .allowsHitTesting(visible)
                .accessibilityHidden(!visible)
                .transition(.opacity)
        }
        .animation(.easeOut(duration: 0.2), value: visible)
    }
}
