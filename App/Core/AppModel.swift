import Photos
import SwiftUI

@MainActor @Observable final class AppModel {
    static let shared = AppModel()

    let people = PeopleStore()
    let show = ShowEngine()
    var access = PHPhotoLibrary.authorizationStatus(for: .readWrite)
    var source = ShowSource.people
    var together = UserDefaults.standard.object(forKey: "together") as? Bool ?? false { didSet { UserDefaults.standard.set(together, forKey: "together") } }
    var albumTitle: String?
    var picked: [String] = []
    var isPreparing = false
    /// Auflösung des Fernsehers, sobald einer per AirPlay oder Kabel verbunden ist.
    var tv: CGSize? { didSet { updateCanvas() } }
    @ObservationIgnored var deviceCanvas = CGSize(width: 1206, height: 2622) { didSet { updateCanvas() } }

    private init() {
        people.onGrowth = { [weak self] in
            guard let self, self.source == .people, self.show.isActive else { return }
            Task { self.show.extend(await self.people.assets(together: self.together)) }
        }
    }

    private func updateCanvas() { show.canvas = tv ?? deviceCanvas }

    func requestAccess() async {
        access = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
        begin()
    }

    func begin() {
        guard access == .authorized || access == .limited, people.phase == .idle else { return }
        people.start(source: show.settings.peopleSource)
    }

    var canStart: Bool {
        switch source {
        case .people: !people.selection.isEmpty
        case .picked: !picked.isEmpty
        default: true
        }
    }

    func play() async {
        isPreparing = true
        defer { isPreparing = false }
        let assets: [PHAsset] = switch source {
        case .people: await people.assets(together: together)
        case .all: await PhotoLibrary.all()
        case .favorites: await PhotoLibrary.favorites()
        case .album(let id): await PhotoLibrary.album(id)
        case .picked: await PhotoLibrary.assets(ids: picked)
        }
        show.peopleNames = source == .people ? people.selectedPersons.compactMap(\.name) : []
        show.start(assets)
    }
}
