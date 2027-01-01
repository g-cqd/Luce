# Security Policy

## Scope

`Luce` processes untrusted camera RAW/DNG/HEIF/JPEG/PNG image containers and XMP sidecar files locally on device. The DNG and lossless JPEG (SOF3) parsers enforce explicit byte, directory, dimension (`<= 100,000`), sample (`<= 512M`), and opcode bounds, plus finiteness-guarded float-to-integer conversions (`CheckedFloatCast`) to prevent crash/OOM/overflow hazards on hostile files.

## Supported Versions

Security fixes land on `main` and the latest App Store / TestFlight release.

## Reporting a Vulnerability

Report security issues privately via [GitHub Security Advisories](https://github.com/g-cqd/Luce/security/advisories/new). Please include a minimal reproducer file (if applicable) and OS/hardware version.
