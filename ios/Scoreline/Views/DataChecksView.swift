import SwiftUI
import UIKit

/// Settings → Check data sources: runs DataChecks and lists the results.
struct DataChecksView: View {
    @State private var results: [DataCheckResult] = []
    @State private var running = false
    /// The report of the last run as a text file, for the share sheet.
    @State private var export: URL?
    @State private var copied = false
    private let total = DataChecks.all.count

    var body: some View {
        List {
            Section {
                Button(running ? "Checking… \(results.count)/\(total)" : "Run checks") { Task { await run() } }
                    .disabled(running)
                if !results.isEmpty && !running {
                    let failed = results.filter { !$0.ok }.count
                    Label(failed == 0 ? "All \(results.count) checks passed" : "\(failed) of \(results.count) checks failed",
                          systemImage: failed == 0 ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                        .foregroundStyle(failed == 0 ? .green : .orange)
                }
            } footer: {
                Text("Tests every data source and parser the app uses against the live services. A failure usually means a website changed its format.")
            }
            if !results.isEmpty && !running {
                Section {
                    if let export {
                        ShareLink(item: export) { Label("Export report", systemImage: "square.and.arrow.up") }
                    }
                    Button {
                        UIPasteboard.general.string = report
                        copied = true
                    } label: {
                        Label(copied ? "Copied" : "Copy report", systemImage: copied ? "checkmark" : "doc.on.doc")
                    }
                } footer: {
                    Text("A text file with every result, the app version and the time.")
                }
            }
            ForEach(groups, id: \.self) { g in
                Section(g) {
                    ForEach(results.filter { $0.group == g }) { r in
                        HStack(alignment: .firstTextBaseline, spacing: 10) {
                            Image(systemName: r.ok ? "checkmark.circle.fill" : "xmark.circle.fill")
                                .foregroundStyle(r.ok ? .green : .red)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(r.name).font(.subheadline.weight(.semibold))
                                Text(r.detail).font(.caption).foregroundStyle(Theme.secondary)
                            }
                            Spacer()
                            Text(String(format: "%.1fs", r.seconds)).font(.caption2).foregroundStyle(Theme.secondary).monospacedDigit()
                        }
                    }
                }
            }
        }
        .navigationTitle("Data sources")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var groups: [String] {
        var seen = Set<String>()
        let present = Set(results.map(\.group))
        return DataChecks.all.map(\.group).filter { present.contains($0) && seen.insert($0).inserted }
    }

    private func run() async {
        running = true
        results = []
        export = nil
        copied = false
        await HTTP.shared.allowAgain()
        let final = await DataChecks.runAll { r in results.append(r) }
        results = final
        export = writeReport()
        running = false
    }

    /// Failed checks first, then the rest.
    private var report: String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "?"
        let build = info?["CFBundleVersion"] as? String ?? "?"
        let now = Date()
        let failed = results.filter { !$0.ok }
        var lines: [String] = [
            "Scoreline \(version) (\(build)) · iOS \(UIDevice.current.systemVersion)",
            "\(Fmt.day(now)) \(Fmt.time(now)) · \(TimeZone.current.identifier)",
            "\(failed.count) of \(results.count) checks failed",
            "",
        ]
        for r in failed + results.filter(\.ok) {
            let mark = r.ok ? "ok    " : "FAILED"
            let seconds = String(format: "%.1fs", r.seconds)
            lines.append("\(mark) \(r.group) / \(r.name) (\(seconds)): \(r.detail)")
        }
        return lines.joined(separator: "\n")
    }

    private func writeReport() -> URL? {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("Scoreline data checks.txt")
        do {
            try report.write(to: file, atomically: true, encoding: .utf8)
            return file
        } catch {
            return nil
        }
    }
}
