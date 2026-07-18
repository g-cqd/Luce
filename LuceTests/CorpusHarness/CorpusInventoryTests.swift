import Foundation
import Testing

/// Prints the on-disk corpus inventory so a run's coverage is self-documenting.
///
/// Deliberately unconditional: it stays green whether or not the corpus is present, printing
/// `[CORPUS]`-prefixed counts per format and path tag. When the corpus is present it also asserts
/// the present subset is non-empty.
@Suite("Corpus inventory")
struct CorpusInventoryTests {
    @Test func printsOnDiskInventory() {
        let index = CorpusIndex.shared
        let present = index.all

        CorpusReporter.line("[CORPUS] manifest: \(index.manifestURL.path)")
        CorpusReporter.line("[CORPUS] corpus dir: \(index.corpusDirectory.path)")
        CorpusReporter.line(
            "[CORPUS] present on disk: \(present.count) / \(index.manifestEntryCount) manifest entries")
        CorpusReporter.line("[CORPUS] isPresent: \(index.isPresent)")

        let formats = Set(present.flatMap(\.formatTags)).sorted()
        for format in formats {
            CorpusReporter.line("[CORPUS]   format \(format): \(index.files(format: format).count)")
        }

        let tags = Set(present.flatMap(\.pathTags)).sorted()
        for tag in tags {
            CorpusReporter.line("[CORPUS]   pathTag \(tag): \(index.files(pathTag: tag).count)")
        }

        // The manifest is committed, so it must always decode to at least one entry.
        #expect(index.manifestEntryCount > 0)

        // When the fetcher has populated the corpus, the present subset must be non-empty and
        // every listed file must actually exist on disk (the present-gate contract).
        let missingCount = present.filter { !$0.exists }.count
        if index.isPresent {
            #expect(!present.isEmpty)
            #expect(missingCount == 0)
        }
    }
}
