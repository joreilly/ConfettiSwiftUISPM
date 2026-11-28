import ConfettiKit
import Livery
import LiveryRcNativePlayer
import LiveryUI
import SwiftUI

/// Reuses the existing Confetti Livery catalogs published from `yschimke/Confetti`'s
/// `livery-templates` branch (`confetti/session@1`, `confetti/section@1`, etc.) and renders them
/// through `LiveryRcNativePlayer`, falling back cleanly to the native SwiftUI views while offline
/// or before the first refresh finishes.
@MainActor
final class ConfettiLiveryController: ObservableObject {
    static let templatesBaseURL = "https://raw.githubusercontent.com/yschimke/Confetti/livery-templates/catalogs"

    let host: LiveryHost
    @Published private(set) var catalogRevision: Int = 0

    init(series: String = "confetti") {
        let baseURL = "\(Self.templatesBaseURL)/\(series)/"
        // Matches yschimke/Confetti's debug configuration (unsigned catalog over HTTPS from one
        // repo). Release builds should switch to `.signed([TrustedKey(...)])`.
        self.host = LiveryHost(
            source: StaticSource(baseURL, id: "confetti-\(series)"),
            trust: .allowUnsigned,
            bundled: TemplateRepository.Bundled.fromBundle(.main, subdirectory: "livery/\(series)"),
            targets: [.inAppNativeSwift],
            directImageHosts: ["sessionize.com", "storage.googleapis.com", "githubusercontent.com"],
            storageName: "confetti-livery-\(series)"
        )
    }

    func refresh() async {
        let result = await host.refresh()
        if case .updated = result {
            catalogRevision += 1
        }
    }
}

struct LiverySessionCardView<Fallback: View>: View {
    @ObservedObject var livery: ConfettiLiveryController
    let session: SessionDetails
    let startTimeLabel: String
    let onOpen: () -> Void
    @ViewBuilder let fallback: () -> Fallback

    private var data: [String: JSONValue] {
        var payload: [String: JSONValue] = [
            "title": .string(String(session.title.prefix(120))),
            "time": .string(String(startTimeLabel.prefix(20))),
            "live": .bool(false),
            "bookmarked": .bool(false),
        ]
        if let speakers = session.sessionSpeakers(), !speakers.isEmpty {
            payload["speakers"] = .string(String(speakers.prefix(80)))
        }
        if let room = session.room?.name, !room.isEmpty {
            payload["room"] = .string(String(room.prefix(30)))
        }
        return payload
    }

    private var router: ActionRouter {
        ActionRouter(
            handlers: [
                "app:open-session": { _, _, _ in
                    await MainActor.run { onOpen() }
                },
            ],
            urlAllowed: { _ in false }
        )
    }

    var body: some View {
        LiverySlotView(
            key: "\(session.id)-\(livery.catalogRevision)",
            actions: router,
            events: { _ in },
            plan: {
                await livery.host.plan(
                    contract: "confetti/session@1",
                    data: data
                )
            },
            player: { input in
                LiveryRcNativePlayer(input: input, host: livery.host)
                    .frame(minHeight: 72)
            },
            fallback: { _ in
                fallback()
            }
        )
    }
}

struct LiverySectionHeaderView<Fallback: View>: View {
    @ObservedObject var livery: ConfettiLiveryController
    let title: String
    @ViewBuilder let fallback: () -> Fallback

    var body: some View {
        LiverySlotView(
            key: "section-\(title)-\(livery.catalogRevision)",
            actions: ActionRouter(handlers: [:], urlAllowed: { _ in false }),
            events: { _ in },
            plan: {
                await livery.host.plan(
                    contract: "confetti/section@1",
                    data: ["title": .string(String(title.prefix(40)))]
                )
            },
            player: { input in
                LiveryRcNativePlayer(input: input, host: livery.host)
                    .frame(minHeight: 28)
            },
            fallback: { _ in
                fallback()
            }
        )
    }
}
