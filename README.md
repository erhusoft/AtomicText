# AtomicText

Capa de tipografía, métricas y composición de texto compatible con `CoreText` del **Atomic SDK**.

Su función es resolver fuentes y medir/formatear texto para el layout y renderizado del resto del stack, usando **DirectWrite** en Windows y el framework nativo del sistema en macOS.

## De qué se encarga
- **Fuentes:** `CTFont` y `CTFontDescriptor` sobre `IDWriteFont` / `IDWriteFontFamily`.
- **Formato de texto:** `CTLine`, `CTRun` y `CTFramesetter` sobre `IDWriteTextLayout`.
- **Métricas:** glifos, límites (*bounds*), avances y saltos de línea para la medición de layout en `AtomicCore`.
