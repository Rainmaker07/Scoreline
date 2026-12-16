import PhotosUI
import SwiftUI
import UIKit

/// Photos the user adds for tennis players, riders and cycling teams. Stored on this
/// iPhone (Documents/CustomPhotos) and shown everywhere in place of the looked-up image.
@MainActor
final class CustomPhotos: ObservableObject {
    static let shared = CustomPhotos()

    enum Kind: String, Codable, CaseIterable {
        case tennis, rider, team
        var title: String {
            switch self {
            case .tennis: return "Tennis player"
            case .rider: return "Rider"
            case .team: return "Cycling team"
            }
        }
    }

    struct Entry: Codable, Identifiable, Hashable {
        let kind: Kind
        let name: String
        var round: Bool
        var added: Date
        var id: String { CustomPhotos.key(kind, name) }
    }

    @Published private(set) var entries: [String: Entry] = [:]
    var images: [String: UIImage] = [:]
    let dir: URL
    private let defaultsKey = "customPhotos"

    private init() {
        dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("CustomPhotos", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        if let data = UserDefaults.standard.data(forKey: defaultsKey),
           let list = try? JSONDecoder().decode([Entry].self, from: data) {
            entries = Dictionary(list.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        }
    }

    nonisolated static func key(_ kind: Kind, _ name: String) -> String {
        let folded = name.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "en"))
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return "\(kind.rawValue):\(folded)"
    }

    func fileName(_ key: String) -> URL {
        // Stable across launches (hashValue is not): letters and digits only.
        let safe = key.unicodeScalars.map { CharacterSet.alphanumerics.contains($0) ? String($0) : "_" }.joined()
        return dir.appendingPathComponent("\(safe).jpg")
    }

    func entry(_ kind: Kind, _ name: String) -> Entry? { entries[Self.key(kind, name)] }

    func image(_ kind: Kind, _ name: String) -> UIImage? {
        let k = Self.key(kind, name)
        guard entries[k] != nil else { return nil }
        if let img = images[k] { return img }
        guard let img = UIImage(contentsOfFile: fileName(k).path) else { return nil }
        images[k] = img
        return img
    }

    func save(_ image: UIImage, kind: Kind, name: String, round: Bool) {
        let k = Self.key(kind, name)
        guard let data = image.jpegData(compressionQuality: 0.9) else { return }
        try? data.write(to: fileName(k), options: .atomic)
        images[k] = image
        entries[k] = Entry(kind: kind, name: name, round: round, added: Date())
        persist()
    }

    func remove(_ kind: Kind, _ name: String) {
        let k = Self.key(kind, name)
        try? FileManager.default.removeItem(at: fileName(k))
        images[k] = nil
        entries[k] = nil
        CloudPhotos.markRemoved(k)
        persist()
    }

    var sorted: [Entry] { entries.values.sorted { ($0.kind.rawValue, $0.name) < ($1.kind.rawValue, $1.name) } }

    func persist() {
        if let data = try? JSONEncoder().encode(Array(entries.values)) { UserDefaults.standard.set(data, forKey: defaultsKey) }
        CloudPhotos.changed()
    }
}

/// The user's photo when there is one, else `fallback`.
struct CustomPhotoOr<Fallback: View>: View {
    let kind: CustomPhotos.Kind
    let name: String
    let size: CGFloat
    @ViewBuilder let fallback: () -> Fallback
    @ObservedObject private var store = CustomPhotos.shared

    var body: some View {
        if let img = store.image(kind, name) {
            CustomPhotoView(image: img, round: store.entry(kind, name)?.round ?? true, size: size)
        } else {
            fallback()
        }
    }
}

struct CustomPhotoView: View {
    let image: UIImage
    let round: Bool
    let size: CGFloat
    var body: some View {
        Image(uiImage: image).resizable().scaledToFill()
            .frame(width: size, height: size)
            .clipShape(RoundedRectangle(cornerRadius: round ? size / 2 : size * 0.2, style: .continuous))
    }
}

private struct CropItem: Identifiable {
    let id = UUID()
    let image: UIImage
}

/// "Edit photo" menu: Choose from Photos, Paste image, Remove.
struct CustomPhotoMenu: View {
    let kind: CustomPhotos.Kind
    let name: String
    @ObservedObject private var store = CustomPhotos.shared
    @State private var picking = false
    @State private var item: PhotosPickerItem?
    @State private var cropping: CropItem?
    @State private var noImage = false

    var body: some View {
        Menu {
            Button { picking = true } label: { Label("Choose from Photos", systemImage: "photo.on.rectangle") }
            Button {
                if let img = UIPasteboard.general.image { cropping = CropItem(image: img) } else { noImage = true }
            } label: { Label("Paste image", systemImage: "doc.on.clipboard") }
            if store.entry(kind, name) != nil {
                Button(role: .destructive) { store.remove(kind, name) } label: { Label("Remove photo", systemImage: "trash") }
            }
        } label: {
            Image(systemName: store.entry(kind, name) == nil ? "camera.fill" : "pencil")
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(.black)
                .frame(width: 30, height: 30)
                .background(Color.white, in: Circle())
                .shadow(color: .black.opacity(0.3), radius: 3)
        }
        .accessibilityLabel("Edit photo")
        .photosPicker(isPresented: $picking, selection: $item, matching: .images)
        .onChange(of: item) { _, new in
            guard let new else { return }
            Task {
                if let data = try? await new.loadTransferable(type: Data.self), let img = UIImage(data: data) {
                    cropping = CropItem(image: img)
                }
                item = nil
            }
        }
        .sheet(item: $cropping) { c in
            PhotoCropView(image: c.image, initialRound: store.entry(kind, name)?.round ?? (kind != .team)) { out, round in
                store.save(out, kind: kind, name: name, round: round)
            }
        }
        .alert("No image on the clipboard", isPresented: $noImage) { Button("OK", role: .cancel) {} } message: {
            Text("Copy an image (for example from Safari: touch and hold the image, then Copy), then try again.")
        }
    }
}

/// Square crop with pinch-to-zoom and drag; round or square.
struct PhotoCropView: View {
    let image: UIImage
    let onSave: (UIImage, Bool) -> Void
    @State private var round: Bool
    @State private var scale: CGFloat = 1
    @State private var lastScale: CGFloat = 1
    @State private var offset: CGSize = .zero
    @State private var lastOffset: CGSize = .zero
    @Environment(\.dismiss) private var dismiss
    private let side: CGFloat = 280

    init(image: UIImage, initialRound: Bool, onSave: @escaping (UIImage, Bool) -> Void) {
        self.image = image
        self.onSave = onSave
        _round = State(initialValue: initialRound)
    }

    private var canvas: some View {
        Image(uiImage: image).resizable().scaledToFill()
            .frame(width: side, height: side)
            .scaleEffect(scale)
            .offset(offset)
            .frame(width: side, height: side)
            .clipped()
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 24) {
                Picker("Shape", selection: $round) {
                    Text("Round").tag(true)
                    Text("Square").tag(false)
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 40)
                canvas
                    .overlay {
                        // Dim what falls outside the crop shape.
                        Rectangle().fill(.black.opacity(0.55))
                            .mask {
                                Rectangle().overlay {
                                    RoundedRectangle(cornerRadius: round ? side / 2 : side * 0.2, style: .continuous).blendMode(.destinationOut)
                                }
                                .compositingGroup()
                            }
                            .allowsHitTesting(false)
                    }
                    .overlay(RoundedRectangle(cornerRadius: round ? side / 2 : side * 0.2, style: .continuous).stroke(.white.opacity(0.8), lineWidth: 1.5))
                    .contentShape(Rectangle())
                    .gesture(
                        SimultaneousGesture(
                            MagnificationGesture()
                                .onChanged { scale = max(1, min(6, lastScale * $0)) }
                                .onEnded { _ in lastScale = scale },
                            DragGesture()
                                .onChanged { offset = CGSize(width: lastOffset.width + $0.translation.width, height: lastOffset.height + $0.translation.height) }
                                .onEnded { _ in lastOffset = offset }
                        )
                    )
                Text("Pinch to zoom, drag to move.").font(.footnote).foregroundStyle(.secondary)
                Spacer()
            }
            .padding(.top, 24)
            .navigationTitle("Crop photo")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        let renderer = ImageRenderer(content: canvas)
                        renderer.scale = 600 / side
                        if let out = renderer.uiImage { onSave(out, round) }
                        dismiss()
                    }
                    .bold()
                }
            }
        }
        .preferredColorScheme(.dark)
    }
}

/// Settings > Custom photos.
struct CustomPhotosList: View {
    @ObservedObject private var store = CustomPhotos.shared

    var body: some View {
        List {
            if store.entries.isEmpty {
                Text("No custom photos yet. Open a tennis player, rider or cycling team and tap the camera button on the photo.")
                    .foregroundStyle(.secondary)
            }
            ForEach(store.sorted) { e in
                HStack(spacing: 12) {
                    if let img = store.image(e.kind, e.name) { CustomPhotoView(image: img, round: e.round, size: 44) }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(e.name).font(.body.weight(.semibold))
                        Text("\(e.kind.title) · \(e.round ? "Round" : "Square")").font(.caption).foregroundStyle(.secondary)
                    }
                }
                .swipeActions {
                    Button(role: .destructive) { store.remove(e.kind, e.name) } label: { Label("Remove", systemImage: "trash") }
                }
            }
        }
        .navigationTitle("Custom photos")
        .navigationBarTitleDisplayMode(.inline)
    }
}
