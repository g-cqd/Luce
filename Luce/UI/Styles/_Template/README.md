# Style Template

Copy this folder when adding a new styled component. Replace every `_Template`
identifier with the component's name (e.g. `StatusChip`, `ValueSlider`) and
delete the `_` prefix. Remove the `#if DEBUG_STYLE_TEMPLATE` gates so the
files compile into the production target.

See `Docs/Plans/2026-04-20-Style-Paradigm-Decomposition-Plan.md` §Target
Architecture for the full four-part contract rationale. The short version:

| File                                     | Role                                                                 |
|------------------------------------------|----------------------------------------------------------------------|
| `_TemplateStyleConfiguration.swift`      | Semantic input bag passed to every style's `makeBody`.               |
| `_TemplateStyle.swift`                   | Style protocol — `DynamicProperty`, `makeBody(configuration:)`.      |
| `_TemplateStyle+Environment.swift`       | `@Entry` key, `.templateStyle(_:)` modifier, `.automatic` accessor.  |
| `Default_TemplateStyle.swift`            | Phase-0 baseline — draws exactly the pre-refactor pixels.            |
| `UserCustom_TemplateStyle.swift`         | Stub for designer-authored variants.                                 |

The template files are prefixed with `_` and gated on `DEBUG_STYLE_TEMPLATE`
so the skeleton ships in-tree for copy-from-source discoverability without
affecting release builds. Copy, rename, and remove the flag in the new
folder.

## Workflow

1. Copy `Luce/UI/Styles/_Template/` → `Luce/UI/Styles/<ComponentName>/`.
2. Rename each file (`_Template` → `<ComponentName>`; drop the leading `_`).
3. Remove the `#if DEBUG_STYLE_TEMPLATE` / `#endif` gates.
4. Fill in `Configuration` with the semantic fields the shell must expose.
5. Port the existing component body into `Default<ComponentName>Style.makeBody`
   *verbatim*. Resist normalizing values in the same commit — land the
   refactor first, normalize later with a visible diff.
6. Add a snapshot test matrix under `LuceTests/Snapshots/Baseline/<ComponentName>/`.
