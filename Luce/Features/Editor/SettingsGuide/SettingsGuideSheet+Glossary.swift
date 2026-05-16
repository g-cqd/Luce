import SwiftUI

extension SettingsGuideSheet {
    var glossarySection: some View {
        Section {
            ForEach(GlossaryTerm.all) { term in
                GlossaryRow(level: level, term: term)
            }
        } header: {
            Text("Glossary")
        } footer: {
            Text("Terms used in the descriptions above.")
        }
    }
}
