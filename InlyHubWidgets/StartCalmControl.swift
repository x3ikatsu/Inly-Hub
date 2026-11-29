// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Lock Screen and Control Center control that opens Calm. The intent runs in the app.
// Public Hub only. Inly Admin does not register this control.

#if !INLY_ADMIN
import AppIntents
import SwiftUI
import WidgetKit

struct StartCalmControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "com.inly.hub.startCalm") {
            ControlWidgetButton(action: StartCalmSessionIntent()) {
                Label("Calm", systemImage: "lungs")
            }
        }
        .displayName("Calm")
        .description("Open Calm in Inly.")
    }
}
#endif
