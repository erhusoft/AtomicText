// The part of DirectWrite that does what CoreText does on the Mac. It is only built for Windows.
#ifndef CDIRECTWRITE_H
#define CDIRECTWRITE_H

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef struct {
    const uint16_t *family;
    double size;
    /// From 100 to 900.
    double weight;
    bool isItalic;
    /// How wide the letters are, as DirectWrite counts it: 5 is normal, 1 the narrowest and 9 the widest.
    int32_t stretch;
    double kerning;
    bool hasEvenDigits, hasLowercaseSmallCaps, hasUppercaseSmallCaps;
    bool isUnderlined, isStruck;
} DWFont;

typedef struct { double ascent, descent, lineGap, capHeight, xHeight; } DWFontMetrics;
typedef struct { uint32_t length, trailing, breakLength; double height, baseline; bool isTrimmed; } DWLine;
typedef struct { double x, y, width, height; uint32_t location, length; bool isRightToLeft; } DWArea;

/// Whether the system has a family of fonts.
bool DWHasFamily(const uint16_t *family);
/// The metrics of a font of one point.
DWFontMetrics DWGetFontMetrics(const DWFont *font);

/// An IDWriteTextLayout. It wraps at `width`, unless it is infinite. `alignment` is leading, trailing or center.
void *DWLayoutCreate(const uint16_t *text, uint32_t length, const DWFont *font, double width, double height, int32_t alignment);
void DWLayoutRelease(void *layout);
void DWLayoutSetFont(void *layout, const DWFont *font, uint32_t location, uint32_t length);
void DWLayoutSetLocale(void *layout, const uint16_t *locale, uint32_t location, uint32_t length);
/// Keeps room for something in place of a character.
void DWLayoutSetObject(void *layout, uint32_t location, double width, double height, double baseline);
/// Every line is as tall, with its letters standing at `baseline`.
void DWLayoutSetLines(void *layout, double pitch, double baseline);
/// The last line that has room ends with an ellipsis.
void DWLayoutSetEllipsis(void *layout);
void DWLayoutSetWidth(void *layout, double width);
void DWLayoutSetHeight(void *layout, double height);

void DWLayoutGetSize(void *layout, double *width, double *height, uint32_t *lines);
uint32_t DWLayoutGetLines(void *layout, DWLine *lines, uint32_t count);
/// The areas that some characters take, line by line.
uint32_t DWLayoutGetAreas(void *layout, uint32_t location, uint32_t length, DWArea *areas, uint32_t count);
/// How far the drawing goes past the box of the layout, at each side: left, top, right and bottom.
void DWLayoutGetOverhang(void *layout, double *sides);

#ifdef __cplusplus
}
#endif
#endif
