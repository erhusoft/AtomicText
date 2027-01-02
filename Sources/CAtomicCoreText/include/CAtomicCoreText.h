// The part of DirectWrite that AtomicCoreText stands on: faces of fonts, and lines shaped into runs of glyphs.
// It is only built for Windows.
#ifndef CATOMICCORETEXT_H
#define CATOMICCORETEXT_H

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

/// A face of a font: an IDWriteFontFace, and the IDWriteFont it comes from when there is one.
typedef struct ACTFace ACTFace;

/// What a face measures, in its design units: y goes up, and the descent is below the baseline.
typedef struct {
    int32_t unitsPerEm;
    int32_t ascent, descent, lineGap;
    int32_t capHeight, xHeight;
    int32_t underlinePosition, underlineThickness;
    uint32_t glyphCount;
    bool isMonospaced, isColor, isSymbol;
    /// From 1 to 999, 400 is regular.
    int32_t weight;
    /// 0 is upright, 1 oblique, 2 italic.
    int32_t style;
    /// From 1, the narrowest, to 9: 5 is normal.
    int32_t stretch;
    /// Whether DirectWrite makes it bolder or slanted because the family has no such face.
    bool isSimulatedBold, isSimulatedOblique;
} ACTFaceMetrics;

/// The face of the family nearest to a weight, a style and a stretch, in the fonts of the system. Null when the system
/// has no such family.
ACTFace *ACTFaceCreate(const uint16_t *family, int32_t weight, int32_t style, int32_t stretch);
void ACTFaceRetain(ACTFace *face);
void ACTFaceRelease(ACTFace *face);
/// Whether both are the same face of the same file.
bool ACTFaceIsSame(const ACTFace *face, const ACTFace *other);
/// The IDWriteFontFace.
void *ACTFaceGetNative(const ACTFace *face);
void ACTFaceGetMetrics(const ACTFace *face, ACTFaceMetrics *metrics);
/// A name of the face: 0 its family, 1 its PostScript name, 2 its full name, 3 the name of its style. Gives how many
/// characters the name has, and puts as many as there is room for in `buffer`, with a zero after them.
uint32_t ACTFaceGetName(const ACTFace *face, int32_t kind, uint16_t *buffer, uint32_t capacity);
/// The glyph of each code point, 0 when the face has none.
void ACTFaceGetGlyphs(const ACTFace *face, const uint32_t *codePoints, uint32_t count, uint16_t *glyphs);
/// How far each glyph moves the pen, in design units.
void ACTFaceGetAdvances(const ACTFace *face, const uint16_t *glyphs, uint32_t count, int32_t *advances);
/// The box of the ink of each glyph from its origin, in design units and y up: left, bottom, right and top.
void ACTFaceGetBounds(const ACTFace *face, const uint16_t *glyphs, uint32_t count, int32_t *boxes);
/// The bytes of a table of the font, such as 'hhea' or 'post'. Give `context` back to `ACTFaceReleaseTable`.
bool ACTFaceGetTable(const ACTFace *face, uint32_t tag, const uint8_t **data, uint32_t *size, void **context);
void ACTFaceReleaseTable(const ACTFace *face, void *context);
/// The outline of a glyph of `emSize`, y up: a verb for each element (0 move, 1 line, 2 cubic curve, 3 close) and the
/// coordinates of its points one after another. Gives how many verbs there are and, in `pointCount`, how many points;
/// fills the buffers only when they have room for all of them.
uint32_t ACTFaceGetOutline(const ACTFace *face, uint16_t glyph, double emSize, uint8_t *verbs, uint32_t verbCapacity,
                           double *points, uint32_t pointCapacity, uint32_t *pointCount);

/// Some characters of a line in one font, with the kern that goes after each of them.
typedef struct {
    uint32_t location, length;
    const uint16_t *family;
    int32_t weight, style, stretch;
    double size;
    double kern;
    /// Given back in the runs that these characters end up in.
    int32_t tag;
} ACTSpan;

/// Glyphs of one face and one direction, from left to right.
typedef struct {
    /// Kept by the line: retain it to keep it longer.
    ACTFace *face;
    double emSize;
    bool isRightToLeft;
    uint32_t glyphStart, glyphCount;
    /// Where its first glyph is along the line.
    double left;
    int32_t tag;
} ACTRun;

typedef struct ACTLine ACTLine;

/// A line shaped by DirectWrite on one line whatever its length, its runs from left to right. Line breaks stay on it
/// as glyphs of spaces. `locale` may be null, for that of the user.
ACTLine *ACTLineCreate(const uint16_t *text, uint32_t length, const ACTSpan *spans, uint32_t spanCount,
                       bool isRightToLeft, const uint16_t *locale);
void ACTLineRelease(ACTLine *line);
uint32_t ACTLineGetRunCount(const ACTLine *line);
void ACTLineGetRun(const ACTLine *line, uint32_t index, ACTRun *run);
/// The glyphs of all the runs one after the other, with what goes with each.
uint32_t ACTLineGetGlyphCount(const ACTLine *line);
const uint16_t *ACTLineGetGlyphs(const ACTLine *line);
const float *ACTLineGetAdvances(const ACTLine *line);
/// Two for each glyph: how far it is moved to the right, and up.
const float *ACTLineGetOffsets(const ACTLine *line);
/// The character each glyph comes from.
const uint32_t *ACTLineGetStringIndices(const ACTLine *line);
/// Whether the line may break after each character, as DirectWrite finds it.
void ACTLineGetBreakOpportunities(const ACTLine *line, bool *after);

#ifdef __cplusplus
}
#endif
#endif
