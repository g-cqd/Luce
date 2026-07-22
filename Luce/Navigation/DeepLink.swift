import Foundation
import os.log

/// Pure parser that turns an inbound `URL` into a `Router` mutation.
///
/// Keeping the parser side-effect-free (just returns a closure) means:
/// - The caller decides when / on which actor to apply the mutation —
///   `onOpenURL` is already `@MainActor`, so it applies immediately; an
///   App Intent can build the closure off-actor and hop to `@MainActor`
///   once.
/// - The parser is trivially testable via Swift Testing `@Test(arguments:)`:
///   table-driven URL → expected router state pairs, no UI spin-up.
///
/// Grammar (authoritative table in `Docs/NAVIGATION.md`):
///
/// | URL                                          | Effect                                    |
/// |----------------------------------------------|-------------------------------------------|
/// | `luce://editor`                              | `router.reset()`                          |
/// | `luce://editor/export`                       | `router.openExport()`                     |
/// | `luce://editor/presets`                      | `router.openPresets()`                    |
/// | `luce://editor/presets/save`                 | `router.openSavePreset()`                 |
/// | `luce://editor/presets/<id>`                 | `router.openPresets(focus: id)`           |
/// | `luce://editor/metadata`                     | `router.openMetadata()`                   |
/// | `luce://editor/settings-guide?level=<l>`     | `router.openSettingsGuide(level: l)`      |
/// | `luce://editor/library?assetID=<id>`         | `router.openCompactLibrary(focus: id)`    |
///
/// The `luce://` scheme is custom and **unverified** — any app can claim
/// it. Use it for dev / internal flows; shareable content should ship via
/// Universal Links (`https://luce.app/editor/...`, Phase 6). Same grammar,
/// same parser, domain flip only.
///
/// Malformed input is never a crash — unrecognised URLs return `nil` and
/// get logged at `.info` level. The caller is expected to silently drop
/// the event.
enum DeepLink {
    /// Accepted URL schemes — custom for dev, https for Universal Links.
    static let schemes: Set<String> = ["luce", "https"]

    /// `https://` requires this host; `luce://` ignores host and
    /// treats the first path component as the root.
    static let universalLinkHost = "luce.app"

    private static let logger = Logger(subsystem: "app.luce", category: "DeepLink")

    // MARK: - Parse

    /// Returns a closure that applies the URL's intent to a `Router`, or
    /// `nil` if the URL doesn't match the grammar.
    ///
    /// The closure is `@MainActor`-annotated because `Router` is — callers
    /// therefore implicitly need main-actor context to invoke it.
    static func resolve(_ url: URL) -> (@MainActor (Router) -> Void)? {
        guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
            logger.info("Deep link: unparseable URL \(url.absoluteString, privacy: .public)")
            return nil
        }
        guard let scheme = components.scheme?.lowercased(), schemes.contains(scheme) else {
            logger.info(
                "Deep link: unsupported scheme \(components.scheme ?? "nil", privacy: .public)")
            return nil
        }

        // Build a normalised path component list. For `luce://editor/presets`
        // URLComponents reports the host as "editor" and path as "/presets";
        // for `https://luce.app/editor/presets` host is "luce.app" and path
        // is "/editor/presets". Collapse both into ["editor", "presets"].
        let segments: [String] = {
            var acc: [String] = []
            if scheme == "luce" {
                if let host = components.host, !host.isEmpty {
                    acc.append(host.lowercased())
                }
            } else if scheme == "https" {
                guard components.host?.lowercased() == universalLinkHost else { return [] }
            }
            let pathSegments = components.path
                .split(separator: "/", omittingEmptySubsequences: true)
                .map { String($0) }
            acc.append(contentsOf: pathSegments)
            return acc
        }()

        guard segments.first == "editor" else {
            logger.info("Deep link: not an editor URL \(url.absoluteString, privacy: .public)")
            return nil
        }

        let rest = Array(segments.dropFirst())
        let query = queryDictionary(components)

        // Array-literal case patterns don't support `let` bindings, so the
        // dispatch is split: fixed paths in the switch, dynamic paths
        // (`presets/<id>`) in an explicit if-chain above.
        if rest.count == 2, rest[0] == "presets" {
            let tail = rest[1]
            if tail == "save" {
                return { router in router.openSavePreset() }
            }
            let focus = tail
            return { router in router.openPresets(focus: focus) }
        }

        switch rest {
            case []:
                return { router in router.reset() }

            case ["export"]:
                return { router in router.openExport() }

            case ["presets"]:
                return { router in router.openPresets() }

            case ["metadata"]:
                return { router in router.openMetadata() }

            case ["layers"]:
                return { router in router.openLayers() }

            case ["settings-guide"]:
                let level = query["level"].flatMap(GuideLevel.init(rawValue:))
                return { router in router.openSettingsGuide(level: level) }

            case ["library"]:
                let focus = query["assetID"]
                return { router in router.openCompactLibrary(focus: focus) }

            case ["pipeline-settings"]:
                return { router in router.openPipelineSettings() }

            default:
                logger.info(
                    "Deep link: unknown editor route \(url.absoluteString, privacy: .public)")
                return nil
        }
    }

    // MARK: - Inverse (for tests, share sheets, diagnostics)

    /// Build a URL that round-trips back through `resolve(_:)`. Used
    /// for tests and any future share/copy-link affordance. Defaults
    /// to the custom scheme; pass `"https"` once the universal-link
    /// domain is wired.
    static func url(
        for modal: Modal?,
        scheme: String = "luce"
    ) -> URL {
        var components = URLComponents()
        components.scheme = scheme
        components.host = "editor"

        // Components above always produce a valid URL; this constant covers
        // the unreachable nil branch with a non-trapping fallback.
        let fallback = URL(string: "\(scheme)://editor") ?? URL(fileURLWithPath: "/")

        switch modal {
            case nil:
                return components.url ?? fallback

            case .export:
                components.path = "/export"

            case .presets(let focus):
                if let focus {
                    components.path = "/presets/\(focus)"
                } else {
                    components.path = "/presets"
                }

            case .savePreset:
                components.path = "/presets/save"

            case .metadata:
                components.path = "/metadata"

            case .layers:
                components.path = "/layers"

            case .settingsGuide(let level):
                components.path = "/settings-guide"
                if let level {
                    components.queryItems = [URLQueryItem(name: "level", value: level.rawValue)]
                }

            case .pipelineSettings:
                components.path = "/pipeline-settings"
        }
        return components.url ?? fallback
    }

    // MARK: - Helpers

    private static func queryDictionary(_ components: URLComponents) -> [String: String] {
        guard let items = components.queryItems else { return [:] }
        var dict: [String: String] = [:]
        for item in items where item.value != nil {
            dict[item.name] = item.value
        }
        return dict
    }
}
