import SwiftUI
import UIKit

/// Alternate app icons (Settings → Appearance).
struct AppIconPicker: View {
    @State private var current = UIApplication.shared.alternateIconName
    private let icons: [(name: String?, title: String, preview: String)] = [
        (nil, "Classic", "AppIcon"), ("AppIcon-Light", "Light", "AppIcon-Light"),
        ("AppIcon-Glass", "Glass", "AppIcon-Glass"), ("AppIcon-Stadium", "Stadium Lights", "AppIcon-Stadium"),
    ]

    var body: some View {
        Section("App Icon") {
            ForEach(icons, id: \.title) { icon in
                Button {
                    guard UIApplication.shared.supportsAlternateIcons else { return }
                    UIApplication.shared.setAlternateIconName(icon.name) { _ in
                        DispatchQueue.main.async { current = UIApplication.shared.alternateIconName }
                    }
                } label: {
                    HStack(spacing: 12) {
                        Image(uiImage: UIImage(named: icon.preview + "-preview") ?? UIImage())
                            .resizable().frame(width: 40, height: 40)
                            .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                        Text(icon.title).foregroundStyle(.white)
                        Spacer()
                        if current == icon.name { Image(systemName: "checkmark").foregroundStyle(Color.accentColor) }
                    }
                }
            }
        }
    }
}

/// The API-Football key and today's remaining football requests.
struct APIFootballSettings: View {
    @State private var key = UserDefaults.standard.string(forKey: "apiFootballKey") ?? ""
    @State private var quota: String?

    var body: some View {
        Section {
            SecureField("API key", text: $key)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .onSubmit { save() }
            if APIFootball.hasKey {
                LabeledContent("Football today", value: quota ?? "…")
            }
        } header: {
            Text("API-Football key")
        } footer: {
            Text("Adds xG, player ratings, momentum and head-to-head to football matches. Free at dashboard.api-football.com (100 requests a day).")
        }
        // Leaving the page before the wait is over still keeps the key.
        .onDisappear { save() }
        .task(id: key) {
            // A new keystroke cancels this wait, so only the finished key is saved.
            do { try await Task.sleep(nanoseconds: 800_000_000) } catch { return }
            save()
            quota = APIFootball.hasKey ? await APIFootball.quota() : nil
        }
    }

    private func save() { APIFootball.setKey(key) }
}
