import ConfettiKit
import Livery
import LiveryRcNativePlayer
import LiveryUI
import SwiftUI

/// Reuses the existing Confetti Livery catalogs published from `joreilly/Confetti`'s
/// `livery-templates` branch (`confetti/session@1`, `confetti/section@1`, etc.) and renders them
/// through `LiveryRcNativePlayer`, falling back cleanly to the native SwiftUI views while offline
/// or before the first refresh finishes.
@MainActor
final class ConfettiLiveryController: ObservableObject {
    static let templatesBaseURL = "https://raw.githubusercontent.com/joreilly/Confetti/livery-templates/catalogs"

    let host: LiveryHost
    @Published private(set) var catalogRevision: Int = 0

    init(series: String = "confetti") {
        let baseURL = "\(Self.templatesBaseURL)/\(series)/"
        // Matches joreilly/Confetti's debug configuration (unsigned catalog over HTTPS from one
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
    @Environment(\.colorScheme) private var colorScheme
    @ObservedObject var livery: ConfettiLiveryController
    let session: SessionDetails
    let startTimeLabel: String
    let onOpen: () -> Void
    @ViewBuilder let fallback: () -> Fallback

    private var themeMode: String { colorScheme == .dark ? "dark" : "light" }

    private var data: [String: JSONValue] {
        var payload: [String: JSONValue] = [
            "title": .string(String(session.title.prefix(120))),
            "time": .string(String(startTimeLabel.prefix(20))),
            "live": .bool(false),
            "bookmarked": .bool(false),
        ]
        if let speakers = session.sessionSpeakers(), !speakers.isEmpty {
            payload["speakers"] = .string(String(speakers.prefix(80)))
            let items: [JSONValue] = speakers
                .split(separator: ",")
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
                .prefix(4)
                .enumerated()
                .map { index, name in
                    .object([
                        "id": .string("speaker-\(index)"),
                        "name": .string(String(name.prefix(40))),
                    ])
                }
            if !items.isEmpty {
                payload["speakerList"] = .array(items)
            }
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
            key: "\(session.id)-\(livery.catalogRevision)-\(themeMode)",
            actions: router,
            events: { _ in },
            plan: {
                let theme = await livery.host.themeBindings(mode: themeMode)
                return await livery.host.plan(
                    contract: "confetti/session@1",
                    data: data,
                    extra: theme
                )
            },
            player: { input in
                LiveryRcNativePlayer(input: input, host: livery.host)
                    .frame(maxWidth: .infinity)
            },
            fallback: { _ in
                fallback()
            }
        )
    }
}

struct LiverySectionHeaderView<Fallback: View>: View {
    @Environment(\.colorScheme) private var colorScheme
    @ObservedObject var livery: ConfettiLiveryController
    let title: String
    @ViewBuilder let fallback: () -> Fallback

    private var themeMode: String { colorScheme == .dark ? "dark" : "light" }

    var body: some View {
        LiverySlotView(
            key: "section-\(title)-\(livery.catalogRevision)-\(themeMode)",
            actions: ActionRouter(handlers: [:], urlAllowed: { _ in false }),
            events: { _ in },
            plan: {
                let theme = await livery.host.themeBindings(mode: themeMode)
                return await livery.host.plan(
                    contract: "confetti/section@1",
                    data: ["title": .string(String(title.prefix(40)))],
                    extra: theme
                )
            },
            player: { input in
                LiveryRcNativePlayer(input: input, host: livery.host)
                    .frame(maxWidth: .infinity)
            },
            fallback: { _ in
                fallback()
            }
        )
    }
}
