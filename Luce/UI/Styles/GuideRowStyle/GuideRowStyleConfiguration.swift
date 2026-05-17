import SwiftUI

/// Discriminant telling the style which flavour of row is rendering.
///
/// The default style can fork on this to hide fields that don't apply
/// to glossary terms (`range` / `note` are always `nil` for
/// `.glossary`).
enum GuideRowKind: Sendable, Equatable {
    /// A setting entry from one of the RAW / Light / Color / … sections.
    /// May carry `range` and `note`.
    case entry
    /// A glossary term definition. Never carries `range` or `note`.
    case glossary
}

/// Inputs supplied by the `GuideEntry` / `GlossaryRow` shells to the.
///
/// shared `GuideRowStyle`. The shell is responsible for resolving the
/// active `GuideLevel` against its `LeveledText` and handing the style
/// plain `String`s — styles never see the level enum.
struct GuideRowStyleConfiguration {
    /// Whether this row represents a settings-guide entry or a
    /// glossary term.
    let kind: GuideRowKind

    /// Title of the row (setting name or glossary term).
    let title: String

    /// Level-resolved body copy for this row.
    let body: String

    /// Optional caption chip describing the slider's range.
    /// `nil` for glossary rows and for entries without a declared range.
    let range: String?

    /// Optional level-resolved italic footnote below the body.
    /// `nil` for glossary rows and for entries without a note.
    let note: String?
}
