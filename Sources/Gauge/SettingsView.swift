import SwiftUI

/// Gauge's settings surface.
///
/// A minimal `Form` bound to a ``GaugeStore``: it lets the user choose what the
/// menu-bar title shows, flip percentages between "left" and "used", and pick how
/// much cost history to load.
///
/// All settings are written straight through to the store, whose `didSet`
/// observers persist them to `UserDefaults`; this view holds no state of its own.
struct GaugeSettingsView: View {
    /// The shared store backing every Gauge surface.
    @Bindable var store: GaugeStore

    var body: some View {
        Form {
            Section("Menu Bar") {
                Picker("Show", selection: self.$store.menuBarMetric) {
                    ForEach(GaugeMenuBarMetric.allCases, id: \.self) { metric in
                        Text(Self.label(for: metric)).tag(metric)
                    }
                }

                Toggle("Show used instead of left", isOn: self.$store.showUsed)
            }

            Section("Cost History") {
                Stepper(
                    "History: \(self.store.historyDays) day\(self.store.historyDays == 1 ? "" : "s")",
                    value: self.$store.historyDays,
                    in: 1...365)
            }

            Section {
                LabeledContent("About", value: "Gauge \(Self.versionString)")
            }
        }
        .formStyle(.grouped)
        .frame(minWidth: 320)
    }

    // MARK: - Presentation helpers

    /// Human-readable label for a menu-bar metric option.
    private static func label(for metric: GaugeMenuBarMetric) -> String {
        switch metric {
        case .sessionLeft: "Session % left"
        case .weeklyLeft: "Weekly % left"
        case .both: "Both"
        case .iconOnly: "Icon only"
        }
    }

    /// Short app version pulled from the bundle, falling back to a dash.
    private static var versionString: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "–"
    }
}
