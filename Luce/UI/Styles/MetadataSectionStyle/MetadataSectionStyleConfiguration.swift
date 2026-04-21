import SwiftUI

/// Semantic inputs for any `MetadataSectionStyle`.
///
/// A section is a titled grouping of rows inside the inspector (e.g.
/// "Capabilities", "Source", "Capture"). The shell passes the header
/// string and a pre-composed `content` slot; styles decide the section
/// header typography, inter-row spacing inside the section, and the
/// header-to-content gap.
struct MetadataSectionStyleConfiguration {
    /// Header text for the section.
    let title: String
    /// Caller-supplied section body (typically a `VStack` of
    /// `MetadataRow`s or a `CapabilityList`), already resolved.
    let content: AnyView
}
