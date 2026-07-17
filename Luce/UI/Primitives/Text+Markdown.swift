import SwiftUI

extension Text {
    /// Creates a `Text` that parses inline Markdown (bold, italic, code,
    /// links, preserved line breaks) from a runtime `String`.
    ///
    /// `Text(_:)` with a `String` variable picks the non-localised
    /// `StringProtocol` initialiser, which renders the string verbatim
    /// — so `` `code` `` and `**bold**` show up with literal backticks
    /// and asterisks. The two SwiftUI paths that *do* parse Markdown
    /// (`LocalizedStringKey` and `AttributedString`) both require an
    /// explicit conversion. We take the `AttributedString` route here
    /// because it doesn't pull the string through SwiftUI's
    /// localisation lookup (our content isn't localised) and because
    /// `interpretedSyntax: .inlineOnlyPreservingWhitespace` keeps hard
    /// line breaks intact, which the LocalizedStringKey path strips.
    ///
    /// On malformed Markdown the initialiser falls back to a plain
    /// `AttributedString(markdown)` — verbatim rendering — instead of
    /// throwing. Inline-only mode rejects block constructs (headers,
    /// lists, blockquotes); use a separate composition for those.
    init(markdown: String) {
        let options = AttributedString.MarkdownParsingOptions(
            interpretedSyntax: .inlineOnlyPreservingWhitespace
        )
        if let attributed = try? AttributedString(markdown: markdown, options: options) {
            self.init(attributed)
        } else {
            self.init(markdown)
        }
    }
}
