// CoreText under the name of Atomic. On the Mac it is CoreText itself, so an app gets the types of Apple there; on
// Windows it is the same API made over DirectWrite (the other files of this module). Code that uses CoreText only needs
// `import AtomicCoreText` in place of `import CoreText`.
#if canImport(CoreText)
@_exported import CoreText
#endif
