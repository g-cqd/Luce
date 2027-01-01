# Threat Model

`Luce` is a local Apple-platform photo editor with no backend server, no account system, and no outbound network requests.

## Primary Attack Surface: Untrusted Media & Sidecar Files

| Surface | Threat | Mitigation |
| --- | --- | --- |
| DNG / TIFF container parser (`DNGParser.swift`) | OOB reads, IFD cycles, integer overflows, allocation bombs | Bounded `TIFFReader` slices, `maximumDirectoryCount = 64`, `maximumEntriesPerDirectory = 4_096`, `maximumDimension = 100_000`, `maximumSamples = 512_000_000`, `checkedProduct` overflow guards. |
| SOF3 Lossless JPEG decoder (`LosslessJPEGDecoder.swift`) | Huffman table corruption, bitstream overrun, 16-bit predictor overflow | Explicit precision/sample validation, O(n+s) bounded bitstream reader, fuzz/corpus robustness test harness (`LuceTests/CorpusHarness/`). |
| DNG Opcode / Tone Curve math (`DNGGainMapOpcode`, `DNGProfileToneCurve`, `MetalRAWEngine`) | `NaN`/`±∞` or zero-spacing tags trapping `Int(...)` casts | `CheckedFloatCast.toInt(_:clampingTo:)` guards every float-to-Int boundary; verified at 0 findings by `fcheck`. |
| XMP sidecar parser (`XMPParser.swift`) | Malformed XML / extreme numeric values | Pure value parsing with explicit defaults and range clamping on import. |
| Metal compute pipeline (`MetalContext`, `PipelineExecutor`) | GPU memory exhaustion / use-after-free | Bounded `MTLHeap` texture pooling, memory-warning cache flush (`handleMemoryWarning`), `arcleak` = 0 findings, `fcheck` reentrancy/lock-gap = 0 findings. |

## Residual Risks

- Image I/O (`CGImageSource`, `CIRAWFilter`) compatibility fallback delegates parsing of non-DNG proprietary RAWs to Apple system frameworks.
- Release builds must never ship debug/preview fixtures (enforced via `#if DEBUG` gating and `deadwood`).
