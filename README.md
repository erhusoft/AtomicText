# AtomicText

Capa de tipografía, medición y composición de texto compatible con `CoreText` del **Atomic SDK**.

## De qué se encarga
- **Fuentes y líneas:** `CTFont`, `CTFontDescriptor`, `CTLine`, `CTRun` y `CTFramesetter`.
- **Métricas de texto:** glifos, límites, avances y saltos de línea para medición y dibujo.
- **Plataformas:** **DirectWrite** en Windows y `CoreText` nativo del sistema en macOS.

## Dependencias
- [AtomicGraphics](https://github.com/erhusoft/AtomicGraphics)
