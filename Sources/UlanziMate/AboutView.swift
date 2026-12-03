import AppKit
import SwiftUI

/// The About window: the standard panel draws the icon too small.
struct AboutView: View {
    static let windowID = "about"

    private let info = Bundle.main.infoDictionary ?? [:]

    var body: some View {
        VStack(spacing: 10) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .interpolation(.high)
                .frame(width: 192, height: 192)
            Text("Ulanzi Mate")
                .font(.title.bold())
            Text("Version \(string("CFBundleShortVersionString")) (\(string("CFBundleVersion")))")
                .foregroundStyle(.secondary)
                .textSelection(.enabled)
            Text(string("NSHumanReadableCopyright"))
                .font(.footnote)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .padding(.horizontal, 40)
        .padding(.top, 8)
        .padding(.bottom, 28)
        .frame(width: 340)
    }

    private func string(_ key: String) -> String {
        info[key] as? String ?? "?"
    }
}
