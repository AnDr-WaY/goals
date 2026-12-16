import Foundation

/// Deep links into the app's editor window (URL scheme "goals").
///
/// Invariant: editor == goals://editor and add == goals://add. Both URLs are
/// built with URLComponents from compile-time literals and guarded by a
/// precondition, so there is no unguarded force-unwrap of parsed input.
public enum DeepLink {
    /// URL scheme handled by the app.
    public static let scheme: String = "goals"
    /// goals://editor — open/focus the editor window.
    public static let editor: URL = DeepLink.make(host: "editor")
    /// goals://add — open/focus the editor ready to add a new goal.
    public static let add: URL = DeepLink.make(host: "add")

    /// Builds scheme://host from literals; fails loudly (precondition) if Foundation ever rejects them.
    static func make(host: String) -> URL {
        var components = URLComponents()
        components.scheme = DeepLink.scheme
        components.host = host
        guard let url = components.url else {
            preconditionFailure("DeepLink: could not build goals://\(host)")
        }
        return url
    }
}