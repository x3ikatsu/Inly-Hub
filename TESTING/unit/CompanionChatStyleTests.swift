// Public Inly SI chat chrome: colours, contrast, menu, and the locked snapshot.
// Run: TESTING/unit/run-companion-chat-style-tests.sh
#if INLY_XCTEST_HOST
@testable import InlyHub
#endif
import Foundation

@MainActor
enum CompanionChatStyleChecks {
    static var failures = 0
    static func check(_ name: String, _ ok: Bool, _ detail: @autoclosure () -> String = "") {
        print((ok ? "PASS " : "FAIL ") + name + (ok ? "" : "  " + detail()))
        if !ok { failures += 1 }
    }

    static func run() async -> Int {
        failures = 0
        check("bubble is #1C1C1E",
              CompanionChatStyle.bubbleRed == 28.0 / 255.0
                && CompanionChatStyle.bubbleGreen == 28.0 / 255.0
                && CompanionChatStyle.bubbleBlue == 30.0 / 255.0)
        check("bubble corner is rounded and has no tail constant", CompanionChatStyle.bubbleCorner == 18)
        check("Inly SI bubbles keep a right margin", CompanionChatStyle.inlyRightMargin >= 24)

        check("mic fill is #690008",
              CompanionChatStyle.micRed == 105.0 / 255.0
                && CompanionChatStyle.micGreen == 0
                && CompanionChatStyle.micBlue == 8.0 / 255.0)
        check("mic glyph is white",
              CompanionChatStyle.glyphRed == 1 && CompanionChatStyle.glyphGreen == 1 && CompanionChatStyle.glyphBlue == 1)
        let contrast = CompanionChatStyle.micContrast
        check("white glyph on #690008 clears 4.5:1", contrast >= 4.5, String(format: "%.2f", contrast))
        check("white glyph on #690008 clears 7:1", contrast >= 7, String(format: "%.2f", contrast))

        check("placeholder is Message Inly SI", CompanionChatStyle.placeholder == "Message Inly SI")
        check("pill has side margins", CompanionChatStyle.sideMargin >= 16)
        check("pill sits just above the home indicator", CompanionChatStyle.bottomGap > 0 && CompanionChatStyle.bottomGap <= 16)

        check("popover is Camera, Photos, Files", CompanionChatStyle.popoverItems == ["Camera", "Photos", "Files"])
        check("Scan is not in the popover", !CompanionChatStyle.popoverItems.contains("Scan"))
        check("Scan is recorded as hidden", CompanionChatStyle.hiddenItems == ["Scan"])

        check("menu scales and fades", CompanionChatStyle.menuTransitionName(reduceMotion: false) == "scaleAndOpacity")
        check("Reduce Motion cross-fades", CompanionChatStyle.menuTransitionName(reduceMotion: true) == "opacity")

        let t0 = Date(timeIntervalSinceReferenceDate: 1000)
        check("first line shows a time", CompanionChatStyle.showsTimestamp(previous: nil, current: t0))
        check("a short gap hides the time", !CompanionChatStyle.showsTimestamp(previous: t0, current: t0.addingTimeInterval(60)))
        check("a five minute gap shows the time", CompanionChatStyle.showsTimestamp(previous: t0, current: t0.addingTimeInterval(CompanionChatStyle.timestampGap)))

        check("reaction stays off without a mark", CompanionChatStyle.reactionMark(isInly: true, isNotice: false, isLatestInly: true, override: nil) == nil)
        check("reaction stays off for the person's own line", CompanionChatStyle.reactionMark(isInly: false, isNotice: false, isLatestInly: true, override: "✦") == nil)
        check("reaction stays off on a notice", CompanionChatStyle.reactionMark(isInly: true, isNotice: true, isLatestInly: true, override: "✦") == nil)
        check("reaction stays off on an older reply", CompanionChatStyle.reactionMark(isInly: true, isNotice: false, isLatestInly: false, override: "✦") == nil)
        check("reaction shows on the latest Inly SI reply", CompanionChatStyle.reactionMark(isInly: true, isNotice: false, isLatestInly: true, override: " ✦ ") == "✦")

        let shot = """
        background #000000
        header material ultraThin dark
        bubble #1C1C1E corner 18 tail none align leading rightMargin 36
        reaction bottomLeading insideBubble
        status center muted noBubble
        timestamp center muted noBubble gap 300
        bar material ultraThin dark pill side 16 bottom 10
        plus leading round
        placeholder Message Inly SI
        mic #690008 circle whiteGlyph contrast 13.09
        popover Camera,Photos,Files material ultraThin scaleAndOpacity reduceMotion opacity
        hidden Scan
        """
        check("chrome snapshot", CompanionChatStyle.snapshot == shot, CompanionChatStyle.snapshot)

        if failures == 0 {
            print("ALL PASS")
        } else {
            print("FAILURES \(failures)")
        }
        return failures
    }
}

#if !INLY_XCTEST_HOST
@MainActor
@main
struct CompanionChatStyleTests {
    static func main() async {
        let failures = await CompanionChatStyleChecks.run()
        exit(failures == 0 ? 0 : 1)
    }
}
#endif
