# CoreText (DirectWrite Backend)

This package provides the Apple-compatible `CoreText` API on Windows backed by **DirectWrite (DWrite)**.

## Core Capabilities
- Fonts: `CTFont`, `CTFontDescriptor` backed by `IDWriteFont` / `IDWriteFontFamily`
- Text Formatting: `CTLine`, `CTRun`, `CTFramesetter` backed by `IDWriteTextLayout`
- Text Metrics: Glyphs, bounds, advances and line breaks for layout measurement in `SwiftUICore`.
