import Photos
import SwiftUI

/// Fertig geladene kleine Bilder. iOS leert ihn von selbst, wenn der Speicher knapp wird.
@MainActor enum Thumbs {
    private static let cache: NSCache<NSString, UIImage> = { let c = NSCache<NSString, UIImage>(); c.totalCostLimit = 140 << 20; return c }()
    private static func key(_ a: PHAsset, _ pixel: CGFloat) -> NSString { "\(a.localIdentifier)|\(Int(pixel))|\(a.modificationDate?.timeIntervalSince1970 ?? 0)" as NSString }
    static func known(_ a: PHAsset, _ pixel: CGFloat) -> UIImage? { cache.object(forKey: key(a, pixel)) }
    static func load(_ a: PHAsset, _ pixel: CGFloat) async -> UIImage? {
        if let hit = known(a, pixel) { return hit }
        guard let r = await ImageLoader.shared.load(a, maxPixel: pixel) else { return nil }
        if r.isFull { cache.setObject(r.image, forKey: key(a, pixel), cost: Int(r.image.size.width * r.image.scale * r.image.size.height * r.image.scale * 4)) }
        return r.image
    }
}

/// Ein Mediathekbild in passender Größe, auf das wichtigste Motiv ausgerichtet.
struct AssetImage: View {
    let asset: PHAsset?
    var pixel: CGFloat = 700
    @Environment(AppModel.self) private var model
    @State private var item: SlideItem?

    var body: some View {
        GeometryReader { g in
            ZStack {
                Rectangle().fill(.white.opacity(0.07))
                if let item { PhotoCell(item: item, size: g.size, radius: 0, zoom: 1).transition(.opacity) }
            }
        }
        .clipped()
        .task(id: asset?.localIdentifier) {
            guard let asset, item?.id != asset.localIdentifier else { return }
            let wasKnown = Thumbs.known(asset, pixel) != nil
            guard let image = await Thumbs.load(asset, pixel), !Task.isCancelled else { return }
            let insight = model.index.insights[asset.localIdentifier], fresh = SlideItem(asset: asset, image: image, focus: insight?.focus, faces: insight?.boxes ?? [])
            // Schon bekannte Bilder stehen beim Zurückscrollen sofort da.
            if wasKnown { item = fresh } else { withAnimation(.smooth(duration: 0.5)) { item = fresh } }
        }
    }
}

/// Wechselt langsam durch die schönsten eigenen Bilder.
struct HeroCarousel: View {
    let assets: [PHAsset]
    var pixel: CGFloat = 1400
    var isTV = false
    @State private var i = 0
    @State private var zoomed = false
    @State private var isSeen = true

    var body: some View {
        ZStack {
            if !assets.isEmpty {
                AssetImage(asset: assets[i % assets.count], pixel: pixel).id(i).transition(.opacity)
                    .scaleEffect(zoomed ? 1.08 : 1)
            }
        }
        .animation(.smooth(duration: 1.6), value: i)
        .clipped()
        .onScrollVisibilityChange(threshold: 0.05) { isSeen = $0 }
        .task(id: "\(assets.count) \(isSeen)") {
            // Außer Sicht ruht alles.
            guard isSeen else { return }
            if Look.shared.motion == .full || isTV && Look.shared.motion == .balanced { withAnimation(.easeInOut(duration: 14).repeatForever(autoreverses: true)) { zoomed = true } }
            while !Task.isCancelled, assets.count > 1 { try? await Task.sleep(for: .seconds(7)); if !Task.isCancelled { i += 1 } }
        }
    }
}

struct SectionTitle: View {
    let title: String
    var detail: String?
    init(_ title: String, _ detail: String? = nil) { self.title = title; self.detail = detail }
    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).font(.system(.title2, design: .serif, weight: .semibold)).accessibilityAddTraits(.isHeader)
            if let detail { Text(detail).font(.subheadline).foregroundStyle(.secondary) }
        }
        .padding(.horizontal, 20)
    }
}

/// Bildkarte für Themen, Orte und Jahre.
struct CoverCard: View {
    let title: String
    let detail: String
    var symbol: String?
    let asset: PHAsset?
    var width: CGFloat? = 168
    var height: CGFloat = 214
    var progress: Double?

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            AssetImage(asset: asset)
            LinearGradient(colors: [.clear, .black.opacity(0.1), .black.opacity(0.78)], startPoint: .top, endPoint: .bottom)
            VStack(alignment: .leading, spacing: 4) {
                if let symbol { Image(systemName: symbol).font(.footnote.weight(.semibold)).foregroundStyle(Theme.gold) }
                Text(title).font(.system(.headline, design: .serif)).lineLimit(2).multilineTextAlignment(.leading)
                Text(detail).font(.caption).opacity(0.8)
                if let progress { ProgressView(value: progress).tint(Theme.gold).padding(.top, 3) }
            }
            .foregroundStyle(.white).shadow(color: .black.opacity(0.5), radius: 5).padding(14)
        }
        .frame(width: width, height: height)
        .clipShape(.rect(cornerRadius: 26, style: .continuous))
        .overlay { RoundedRectangle(cornerRadius: 26, style: .continuous).strokeBorder(.white.opacity(0.14)) }
        .contentShape(.rect(cornerRadius: 26))
        .accessibilityElement(children: .combine)
    }
}

/// Drückt sich beim Antippen leicht ein.
struct PressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.scaleEffect(configuration.isPressed ? 0.96 : 1).animation(.snappy(duration: 0.25), value: configuration.isPressed)
    }
}

/// Überall sichtbar, solange im Hintergrund gearbeitet wird.
struct ProgressPill: View {
    @Environment(AppModel.self) private var model

    static func isNeeded(_ model: AppModel) -> Bool { model.index.isWorking && model.index.total > 0 && model.index.done < model.index.total || downloadFraction(model) != nil }
    private static func downloadFraction(_ model: AppModel) -> Double? { if case .downloading(let p) = model.show.captions.gemma.status { p } else { nil } }

    var body: some View {
        let index = model.index
        HStack(spacing: 12) {
            if index.isWorking, index.done < index.total {
                ring(index.fraction)
                VStack(alignment: .leading, spacing: 1) {
                    Text(index.state == .paused ? "Entdecken pausiert" : "Fotos werden entdeckt").font(.footnote.weight(.semibold))
                    Text("\(index.done.formatted()) von \(index.total.formatted())" + (index.remaining.map { " · \($0)" } ?? "")).font(.caption2).foregroundStyle(.secondary).monospacedDigit()
                }
                Spacer(minLength: 0)
                Button { index.isPausedByUser.toggle() } label: { Image(systemName: index.isPausedByUser ? "play.fill" : "pause.fill").frame(width: 32, height: 32) }
                    .buttonStyle(.plain).accessibilityLabel(index.isPausedByUser ? "Entdecken fortsetzen" : "Entdecken anhalten")
            }
            if let p = Self.downloadFraction(model) {
                ring(p)
                Text("Gemma \(Int(p * 100)) %").font(.footnote.weight(.semibold)).monospacedDigit()
                if !index.isWorking { Spacer(minLength: 0) }
            }
        }
        .lineLimit(1).padding(.horizontal, 16)
        .contentShape(.rect)
        .onTapGesture { model.tab = .settings }
    }

    private func ring(_ p: Double) -> some View {
        ZStack {
            Circle().stroke(.white.opacity(0.18), lineWidth: 3.5)
            Circle().trim(from: 0, to: p).stroke(Theme.gold, style: StrokeStyle(lineWidth: 3.5, lineCap: .round)).rotationEffect(.degrees(-90))
        }
        .frame(width: 24, height: 24).animation(.smooth, value: p)
        .accessibilityElement().accessibilityLabel("Fortschritt").accessibilityValue("\(Int(p * 100)) Prozent")
    }
}
