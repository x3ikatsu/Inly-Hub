// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).

import SwiftUI
import WidgetKit

@main
struct InlyHubWidgets: WidgetBundle {
    var body: some Widget {
        CalmSessionLiveActivity()
        #if !INLY_ADMIN
        StartCalmControl()
        #endif
        #if INLY_ADMIN
        FocusOnMeLiveActivity()
        TestRunLiveActivity()
        #endif
    }
}
