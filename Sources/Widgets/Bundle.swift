import SwiftUI
import WidgetKit

/// The order here is the order in the widget gallery.
@main
struct SukkariWidgets: WidgetBundle {
    var body: some Widget {
        GlanceWidget()
        BoardWidget()
        PadWidget()
        DoseWidget()
        CountdownWidget()
        HourWidget()
        SlowerWidgets().body
        LiveCardWidget()
        if #available(iOS 18.0, *) { DoseControl() }
    }
}

/// A bundle holds ten at most, so the rest are a bundle within it.
struct SlowerWidgets: WidgetBundle {
    var body: some Widget {
        ProfileWidget()
        TodayWidget()
        TypicalWidget()
        WeekWidget()
        NightWidget()
        A1cWidget()
        SensorWidget()
    }
}
