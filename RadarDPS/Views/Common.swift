import SwiftUI
import UIKit
import PhotosUI

struct GlassCircleButton: View {
    let icon: String
    var tint: Color? = nil
    var size: CGFloat = 50
    var badge: Int = 0
    var active = false
    let action: () -> Void

    var body: some View {
        Button(action: { Haptic.light(); action() }) {
            Image(systemName: icon)
                .font(.system(size: size * 0.38, weight: .semibold))
                .foregroundStyle(active ? .white : (tint ?? .primary))
                .frame(width: size, height: size)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .glassEffect(active ? .regular.tint((tint ?? .radar).opacity(0.85)).interactive() : .regular.interactive(), in: .circle)
        .overlay(alignment: .topTrailing) {
            if badge > 0 {
                Text(badge > 99 ? "99+" : "\(badge)")
                    .font(.caption2.bold()).foregroundStyle(.white)
                    .padding(.horizontal, 5).frame(minWidth: 18, minHeight: 18)
                    .background(Color.radar, in: .capsule)
                    .offset(x: 4, y: -4)
            }
        }
    }
}

struct Pill: View {
    let text: String
    var icon: String? = nil
    var color: Color = .secondary
    var body: some View {
        HStack(spacing: 4) {
            if let icon { Image(systemName: icon) }
            Text(text)
        }
        .font(.caption.weight(.semibold))
        .foregroundStyle(color)
        .padding(.horizontal, 8).padding(.vertical, 4)
        .background(color.opacity(0.14), in: .capsule)
    }
}

struct IconTile: View {
    let icon: String
    let color: Color
    var size: CGFloat = 40
    var body: some View {
        Image(systemName: icon)
            .font(.system(size: size * 0.45, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(color.gradient, in: .rect(cornerRadius: size * 0.28))
    }
}

struct Accordion<Content: View>: View {
    let title: String
    var icon: String
    var count: Int? = nil
    @Binding var open: Bool
    @ViewBuilder var content: () -> Content

    var body: some View {
        VStack(spacing: 0) {
            Button {
                Haptic.select()
                withAnimation(.snappy) { open.toggle() }
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: icon).foregroundStyle(Color.radar).frame(width: 24)
                    Text(title).font(.headline)
                    if let count { Text("\(count)").font(.subheadline).foregroundStyle(.secondary) }
                    Spacer()
                    Image(systemName: "chevron.down").font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
                        .rotationEffect(.degrees(open ? 0 : -90))
                }
                .padding(.horizontal, 16).padding(.vertical, 14)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if open {
                VStack(spacing: 0) { content() }
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 22))
    }
}

@MainActor
final class ImageCache {
    static let shared = ImageCache()
    private let cache = NSCache<NSURL, UIImage>()
    func get(_ u: URL) -> UIImage? { cache.object(forKey: u as NSURL) }
    func set(_ u: URL, _ i: UIImage) { cache.setObject(i, forKey: u as NSURL) }
}

struct RemoteImage: View {
    let url: URL?
    var mode: ContentMode = .fill
    @State private var img: UIImage?
    @State private var failed = false

    var body: some View {
        ZStack {
            if let img { Image(uiImage: img).resizable().aspectRatio(contentMode: mode) }
            else if failed { Image(systemName: "photo").foregroundStyle(.secondary) }
            else { Rectangle().fill(.quaternary).overlay(ProgressView()) }
        }
        .task(id: url) {
            guard let url else { failed = true; return }
            if let c = ImageCache.shared.get(url) { img = c; return }
            if let d = try? await API.shared.download(url), let i = UIImage(data: d) { ImageCache.shared.set(url, i); img = i } else { failed = true }
        }
    }
}

struct Avatar: View {
    let id: Int?
    let name: String
    var size: CGFloat = 40
    @State private var img: UIImage?

    static let colors: [Color] = [Color(hex: 0xFF5E5E), Color(hex: 0xFF9F43), Color(hex: 0x8E7CFF), Color(hex: 0x3EB4FF), Color(hex: 0x2ECC71), Color(hex: 0xFF6FB5), Color(hex: 0x1ABC9C)]

    var body: some View {
        ZStack {
            Circle().fill((Avatar.colors[abs(id ?? name.hashValue) % Avatar.colors.count]).gradient)
            Text(String(name.prefix(1)).uppercased()).font(.system(size: size * 0.42, weight: .semibold)).foregroundStyle(.white)
            if let img { Image(uiImage: img).resizable().scaledToFill().clipShape(Circle()) }
        }
        .frame(width: size, height: size)
        .task(id: id) {
            guard let id, id > 0, !Demo.on, let u = API.shared.avatarURL(id) else { return }
            if let c = ImageCache.shared.get(u) { img = c; return }
            if let d = try? await API.shared.download(u), let i = UIImage(data: d) { ImageCache.shared.set(u, i); img = i }
        }
    }
}

struct SectionLabel: View {
    let text: String
    var body: some View {
        Text(text.uppercased()).font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 20).padding(.top, 8)
    }
}

struct ShareSheet: UIViewControllerRepresentable {
    let items: [Any]
    func makeUIViewController(context: Context) -> UIActivityViewController { UIActivityViewController(activityItems: items, applicationActivities: nil) }
    func updateUIViewController(_ vc: UIActivityViewController, context: Context) {}
}

struct CameraPicker: UIViewControllerRepresentable {
    let onPick: (UIImage) -> Void
    @Environment(\.dismiss) private var dismiss
    func makeUIViewController(context: Context) -> UIImagePickerController {
        let p = UIImagePickerController()
        p.sourceType = UIImagePickerController.isSourceTypeAvailable(.camera) ? .camera : .photoLibrary
        p.delegate = context.coordinator
        return p
    }
    func updateUIViewController(_ vc: UIImagePickerController, context: Context) {}
    func makeCoordinator() -> C { C(self) }
    final class C: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let parent: CameraPicker
        init(_ p: CameraPicker) { parent = p }
        func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            if let i = info[.originalImage] as? UIImage { parent.onPick(i) }
            parent.dismiss()
        }
        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { parent.dismiss() }
    }
}

extension View {
    func cardStyle(_ r: CGFloat = 22) -> some View {
        padding(16).background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: r))
    }
}

func loadPicked(_ items: [PhotosPickerItem]) async -> [UIImage] {
    var out: [UIImage] = []
    for it in items {
        if let d = try? await it.loadTransferable(type: Data.self), let i = UIImage(data: d) { out.append(i) }
    }
    return out
}

func openURL(_ s: String) {
    guard let u = URL(string: s) else { return }
    UIApplication.shared.open(u)
}

func phoneCall(_ phone: String) {
    let digits = phone.filter { $0.isNumber || $0 == "+" }
    openURL("tel:" + digits)
}

func openInMaps(_ lat: Double, _ lon: Double, name: String) {
    if UIApplication.shared.canOpenURL(URL(string: "yandexnavi://")!) { openURL("yandexnavi://build_route_on_map?lat_to=\(lat)&lon_to=\(lon)"); return }
    let q = name.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
    openURL("maps://?daddr=\(lat),\(lon)&q=\(q)")
}
