# Inly Daily

On-device Word of the Day and Person of the Day for InlyHub.

- 365 words and 365 people, bundled as JSON, no network at pick time.
- The day’s entry is deterministic from the user’s local calendar date. The same month and day always map to the same index; February 29 shares February 28.
- Person entries are named, verifiable people with a source URL. Quotes appear only when the attribution is well-documented; otherwise there is no quote.
- Health-related lives are framed as what researchers studied, never as advice. Yuan Shufang’s stone is described as a gift of knowledge for trained practitioners, not as a remedy list.

SwiftUI views follow Inly’s black field, #8B0D16 crimson, `Font.inly`, New York / serif display type, Liquid Glass cards, Reduce Motion, and VoiceOver. A share button exports a branded PNG.

See `INTEGRATION.md` before touching `HomeFeed`, `HubRootView`, or the widget target.

Word of the Day and Person of the Day stay calendar-day picks (they are not check-ins and do not take time). On Mondays the home feed also shows a short Bloodbook check-in card (pub-weekly-bloodbook-checkin). History of those check-ins lives in the check-in sheet, not in this catalog.
