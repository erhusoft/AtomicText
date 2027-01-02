#if defined(_WIN32)
#define WIN32_LEAN_AND_MEAN
#define NOMINMAX
#include <windows.h>
#include <d2d1.h>
#include <dwrite_3.h>
#include <wrl/client.h>
#include <algorithm>
#include <atomic>
#include <string>
#include <vector>
#include "../include/CAtomicCoreText.h"

using Microsoft::WRL::ComPtr;
static_assert(sizeof(wchar_t) == sizeof(uint16_t), "texts are in UTF-16");

static IDWriteFactory1 *factory() {
    static IDWriteFactory1 *made = [] {
        IDWriteFactory1 *made = nullptr;
        DWriteCreateFactory(DWRITE_FACTORY_TYPE_SHARED, __uuidof(IDWriteFactory1), (IUnknown **)&made);
        return made;
    }();
    return made;
}

static IDWriteFontCollection *systemFonts() {
    static IDWriteFontCollection *made = [] {
        IDWriteFontCollection *made = nullptr;
        if (factory()) factory()->GetSystemFontCollection(&made, FALSE);
        return made;
    }();
    return made;
}

static const wchar_t *wide(const uint16_t *text) { return (const wchar_t *)text; }

// MARK: - Faces

struct ACTFace {
    std::atomic<int> references{1};
    ComPtr<IDWriteFontFace> face;
    ComPtr<IDWriteFont> font;
};

static ACTFace *makeFace(ComPtr<IDWriteFontFace> face, ComPtr<IDWriteFont> font) {
    if (!face) return nullptr;
    if (!font && systemFonts()) systemFonts()->GetFontFromFontFace(face.Get(), &font);
    auto made = new ACTFace();
    made->face = face;
    made->font = font;
    return made;
}

ACTFace *ACTFaceCreate(const uint16_t *family, int32_t weight, int32_t style, int32_t stretch) {
    if (!systemFonts() || !family) return nullptr;
    UINT32 index = 0;
    BOOL exists = FALSE;
    if (FAILED(systemFonts()->FindFamilyName(wide(family), &index, &exists)) || !exists) return nullptr;
    ComPtr<IDWriteFontFamily> found;
    ComPtr<IDWriteFont> font;
    ComPtr<IDWriteFontFace> face;
    if (FAILED(systemFonts()->GetFontFamily(index, &found))
        || FAILED(found->GetFirstMatchingFont((DWRITE_FONT_WEIGHT)std::clamp(weight, 1, 999),
                                              (DWRITE_FONT_STRETCH)std::clamp(stretch, 1, 9), (DWRITE_FONT_STYLE)std::clamp(style, 0, 2), &font))
        || FAILED(font->CreateFontFace(&face))) {
        return nullptr;
    }
    return makeFace(face, font);
}

void ACTFaceRetain(ACTFace *face) { if (face) face->references++; }
void ACTFaceRelease(ACTFace *face) { if (face && --face->references == 0) delete face; }
void *ACTFaceGetNative(const ACTFace *face) { return face ? face->face.Get() : nullptr; }

bool ACTFaceIsSame(const ACTFace *face, const ACTFace *other) {
    if (!face || !other) return false;
    if (face->face.Get() == other->face.Get()) return true;
    if (face->face->GetIndex() != other->face->GetIndex() || face->face->GetSimulations() != other->face->GetSimulations()) return false;
    UINT32 count = 1, otherCount = 1;
    ComPtr<IDWriteFontFile> file, otherFile;
    if (FAILED(face->face->GetFiles(&count, &file)) || FAILED(other->face->GetFiles(&otherCount, &otherFile)) || !file || !otherFile) return false;
    const void *key = nullptr, *otherKey = nullptr;
    UINT32 size = 0, otherSize = 0;
    if (FAILED(file->GetReferenceKey(&key, &size)) || FAILED(otherFile->GetReferenceKey(&otherKey, &otherSize))) return false;
    return size == otherSize && memcmp(key, otherKey, size) == 0;
}

void ACTFaceGetMetrics(const ACTFace *face, ACTFaceMetrics *metrics) {
    *metrics = {};
    if (!face) return;
    DWRITE_FONT_METRICS found = {};
    face->face->GetMetrics(&found);
    metrics->unitsPerEm = found.designUnitsPerEm;
    metrics->ascent = found.ascent;
    metrics->descent = found.descent;
    metrics->lineGap = found.lineGap;
    metrics->capHeight = found.capHeight;
    metrics->xHeight = found.xHeight;
    metrics->underlinePosition = found.underlinePosition;
    metrics->underlineThickness = found.underlineThickness;
    metrics->glyphCount = face->face->GetGlyphCount();
    metrics->isSymbol = face->face->IsSymbolFont();
    ComPtr<IDWriteFontFace1> face1;
    if (SUCCEEDED(face->face.As(&face1))) metrics->isMonospaced = face1->IsMonospacedFont();
    ComPtr<IDWriteFontFace2> face2;
    if (SUCCEEDED(face->face.As(&face2))) metrics->isColor = face2->IsColorFont();
    DWRITE_FONT_SIMULATIONS simulations = face->face->GetSimulations();
    metrics->isSimulatedBold = (simulations & DWRITE_FONT_SIMULATIONS_BOLD) != 0;
    metrics->isSimulatedOblique = (simulations & DWRITE_FONT_SIMULATIONS_OBLIQUE) != 0;
    if (face->font) {
        metrics->weight = face->font->GetWeight();
        metrics->style = face->font->GetStyle();
        metrics->stretch = face->font->GetStretch();
    } else {
        metrics->weight = 400;
        metrics->stretch = 5;
    }
}

/// The name in English if there is one, or else the first.
static std::wstring pick(IDWriteLocalizedStrings *strings) {
    if (!strings || strings->GetCount() == 0) return L"";
    UINT32 index = 0;
    BOOL exists = FALSE;
    if (FAILED(strings->FindLocaleName(L"en-us", &index, &exists)) || !exists) index = 0;
    UINT32 length = 0;
    if (FAILED(strings->GetStringLength(index, &length))) return L"";
    std::wstring name(length + 1, L'\0');
    if (FAILED(strings->GetString(index, name.data(), length + 1))) return L"";
    name.resize(length);
    return name;
}

uint32_t ACTFaceGetName(const ACTFace *face, int32_t kind, uint16_t *buffer, uint32_t capacity) {
    if (!face || !face->font) return 0;
    std::wstring name;
    ComPtr<IDWriteLocalizedStrings> strings;
    BOOL exists = FALSE;
    switch (kind) {
    case 0: {
        ComPtr<IDWriteFontFamily> family;
        if (SUCCEEDED(face->font->GetFontFamily(&family)) && SUCCEEDED(family->GetFamilyNames(&strings))) name = pick(strings.Get());
        break;
    }
    case 1:
        if (SUCCEEDED(face->font->GetInformationalStrings(DWRITE_INFORMATIONAL_STRING_POSTSCRIPT_NAME, &strings, &exists)) && exists) {
            name = pick(strings.Get());
        }
        break;
    case 2:
        if (SUCCEEDED(face->font->GetInformationalStrings(DWRITE_INFORMATIONAL_STRING_FULL_NAME, &strings, &exists)) && exists) {
            name = pick(strings.Get());
        }
        break;
    default:
        if (SUCCEEDED(face->font->GetFaceNames(&strings))) name = pick(strings.Get());
        break;
    }
    if (buffer && capacity > 0) {
        uint32_t count = std::min<uint32_t>((uint32_t)name.size(), capacity - 1);
        memcpy(buffer, name.data(), count * sizeof(uint16_t));
        buffer[count] = 0;
    }
    return (uint32_t)name.size();
}

void ACTFaceGetGlyphs(const ACTFace *face, const uint32_t *codePoints, uint32_t count, uint16_t *glyphs) {
    if (!face || count == 0) return;
    if (FAILED(face->face->GetGlyphIndices(codePoints, count, glyphs))) memset(glyphs, 0, count * sizeof(uint16_t));
}

void ACTFaceGetAdvances(const ACTFace *face, const uint16_t *glyphs, uint32_t count, int32_t *advances) {
    if (!face || count == 0) return;
    std::vector<DWRITE_GLYPH_METRICS> metrics(count);
    if (FAILED(face->face->GetDesignGlyphMetrics(glyphs, count, metrics.data(), FALSE))) {
        memset(advances, 0, count * sizeof(int32_t));
        return;
    }
    for (uint32_t i = 0; i < count; i++) advances[i] = (int32_t)metrics[i].advanceWidth;
}

void ACTFaceGetBounds(const ACTFace *face, const uint16_t *glyphs, uint32_t count, int32_t *boxes) {
    if (!face || count == 0) return;
    std::vector<DWRITE_GLYPH_METRICS> metrics(count);
    if (FAILED(face->face->GetDesignGlyphMetrics(glyphs, count, metrics.data(), FALSE))) {
        memset(boxes, 0, count * 4 * sizeof(int32_t));
        return;
    }
    for (uint32_t i = 0; i < count; i++) {
        const auto &m = metrics[i];
        boxes[i * 4 + 0] = m.leftSideBearing;
        boxes[i * 4 + 1] = m.verticalOriginY - (int32_t)m.advanceHeight + m.bottomSideBearing;
        boxes[i * 4 + 2] = (int32_t)m.advanceWidth - m.rightSideBearing;
        boxes[i * 4 + 3] = m.verticalOriginY - m.topSideBearing;
    }
}

bool ACTFaceGetTable(const ACTFace *face, uint32_t tag, const uint8_t **data, uint32_t *size, void **context) {
    *data = nullptr;
    *size = 0;
    *context = nullptr;
    if (!face) return false;
    BOOL exists = FALSE;
    const void *bytes = nullptr;
    UINT32 count = 0;
    // DirectWrite reads the tag with its first letter in the lowest byte.
    UINT32 swapped = ((tag >> 24) & 0xFF) | ((tag >> 8) & 0xFF00) | ((tag << 8) & 0xFF0000) | ((tag << 24) & 0xFF000000);
    if (FAILED(face->face->TryGetFontTable(swapped, &bytes, &count, context, &exists)) || !exists) return false;
    *data = (const uint8_t *)bytes;
    *size = count;
    return true;
}

void ACTFaceReleaseTable(const ACTFace *face, void *context) {
    if (face && context) face->face->ReleaseFontTable(context);
}

namespace {
/// Keeps the outline of a glyph as verbs and points, y up.
/// It lives on the stack of the call that asks for the outline, so it counts references only for form.
struct OutlineSink final : IDWriteGeometrySink {
    std::atomic<ULONG> references{1};
    std::vector<uint8_t> verbs;
    std::vector<double> points;
    IFACEMETHOD(QueryInterface)(REFIID iid, void **object) override {
        if (iid == __uuidof(IUnknown) || iid == __uuidof(IDWriteGeometrySink)) {
            *object = static_cast<IDWriteGeometrySink *>(this);
            AddRef();
            return S_OK;
        }
        *object = nullptr;
        return E_NOINTERFACE;
    }
    IFACEMETHOD_(ULONG, AddRef)() override { return ++references; }
    IFACEMETHOD_(ULONG, Release)() override { return --references; }
    IFACEMETHOD_(void, SetFillMode)(D2D1_FILL_MODE) override {}
    IFACEMETHOD_(void, SetSegmentFlags)(D2D1_PATH_SEGMENT) override {}
    IFACEMETHOD_(void, BeginFigure)(D2D1_POINT_2F start, D2D1_FIGURE_BEGIN) override {
        verbs.push_back(0);
        points.push_back(start.x);
        points.push_back(-start.y);
    }
    IFACEMETHOD_(void, AddLines)(const D2D1_POINT_2F *added, UINT32 count) override {
        for (UINT32 i = 0; i < count; i++) {
            verbs.push_back(1);
            points.push_back(added[i].x);
            points.push_back(-added[i].y);
        }
    }
    IFACEMETHOD_(void, AddBeziers)(const D2D1_BEZIER_SEGMENT *added, UINT32 count) override {
        for (UINT32 i = 0; i < count; i++) {
            verbs.push_back(2);
            for (auto p : {added[i].point1, added[i].point2, added[i].point3}) {
                points.push_back(p.x);
                points.push_back(-p.y);
            }
        }
    }
    IFACEMETHOD_(void, EndFigure)(D2D1_FIGURE_END) override { verbs.push_back(3); }
    IFACEMETHOD(Close)() override { return S_OK; }
};
}

uint32_t ACTFaceGetOutline(const ACTFace *face, uint16_t glyph, double emSize, uint8_t *verbs, uint32_t verbCapacity,
                           double *points, uint32_t pointCapacity, uint32_t *pointCount) {
    *pointCount = 0;
    if (!face) return 0;
    OutlineSink outline;
    OutlineSink *sink = &outline;
    if (FAILED(face->face->GetGlyphRunOutline((FLOAT)emSize, &glyph, nullptr, nullptr, 1, FALSE, FALSE, sink))) return 0;
    uint32_t pairs = (uint32_t)(sink->points.size() / 2);
    *pointCount = pairs;
    if (verbs && points && verbCapacity >= sink->verbs.size() && pointCapacity >= pairs) {
        memcpy(verbs, sink->verbs.data(), sink->verbs.size());
        memcpy(points, sink->points.data(), sink->points.size() * sizeof(double));
    }
    return (uint32_t)sink->verbs.size();
}

// MARK: - Lines

namespace {
/// Marks the characters of a span, so that the runs they end up in can be told apart.
struct Tag : IUnknown {
    std::atomic<ULONG> references{1};
    int32_t value = 0;
    IFACEMETHOD(QueryInterface)(REFIID riid, void **object) override {
        if (riid == __uuidof(IUnknown)) {
            *object = static_cast<IUnknown *>(this);
            AddRef();
            return S_OK;
        }
        *object = nullptr;
        return E_NOINTERFACE;
    }
    IFACEMETHOD_(ULONG, AddRef)() override { return ++references; }
    IFACEMETHOD_(ULONG, Release)() override {
        ULONG left = --references;
        if (left == 0) delete this;
        return left;
    }
};

struct CapturedRun {
    ACTFace *face = nullptr;
    double emSize = 0;
    bool isRightToLeft = false;
    uint32_t glyphStart = 0, glyphCount = 0;
    double left = 0;
    int32_t tag = 0;
};
}

struct ACTLine {
    std::vector<CapturedRun> runs;
    std::vector<uint16_t> glyphs;
    std::vector<float> advances;
    std::vector<float> offsets;
    std::vector<uint32_t> indices;
    std::vector<bool> breaks;
};

namespace {
/// Takes the glyph runs of a layout as it draws them.
/// It lives on the stack of the call that lays the line out, so it counts references only for form.
struct Capture final : IDWriteTextRenderer {
    std::atomic<ULONG> references{1};
    ACTLine *line = nullptr;

    IFACEMETHOD(QueryInterface)(REFIID iid, void **object) override {
        if (iid == __uuidof(IUnknown) || iid == __uuidof(IDWritePixelSnapping) || iid == __uuidof(IDWriteTextRenderer)) {
            *object = static_cast<IDWriteTextRenderer *>(this);
            AddRef();
            return S_OK;
        }
        *object = nullptr;
        return E_NOINTERFACE;
    }
    IFACEMETHOD_(ULONG, AddRef)() override { return ++references; }
    IFACEMETHOD_(ULONG, Release)() override { return --references; }

    IFACEMETHOD(IsPixelSnappingDisabled)(void *, BOOL *disabled) override { *disabled = TRUE; return S_OK; }
    IFACEMETHOD(GetCurrentTransform)(void *, DWRITE_MATRIX *transform) override {
        *transform = {1, 0, 0, 1, 0, 0};
        return S_OK;
    }
    IFACEMETHOD(GetPixelsPerDip)(void *, FLOAT *pixels) override { *pixels = 1; return S_OK; }
    IFACEMETHOD(DrawUnderline)(void *, FLOAT, FLOAT, const DWRITE_UNDERLINE *, IUnknown *) override { return S_OK; }
    IFACEMETHOD(DrawStrikethrough)(void *, FLOAT, FLOAT, const DWRITE_STRIKETHROUGH *, IUnknown *) override { return S_OK; }
    IFACEMETHOD(DrawInlineObject)(void *, FLOAT, FLOAT, IDWriteInlineObject *, BOOL, BOOL, IUnknown *) override { return S_OK; }

    IFACEMETHOD(DrawGlyphRun)(void *, FLOAT originX, FLOAT, DWRITE_MEASURING_MODE, const DWRITE_GLYPH_RUN *glyphRun,
                              const DWRITE_GLYPH_RUN_DESCRIPTION *description, IUnknown *effect) override {
        if (!glyphRun || glyphRun->glyphCount == 0) return S_OK;
        CapturedRun run;
        run.face = makeFace(glyphRun->fontFace, nullptr);
        run.emSize = glyphRun->fontEmSize;
        run.isRightToLeft = (glyphRun->bidiLevel & 1) != 0;
        run.glyphStart = (uint32_t)line->glyphs.size();
        run.glyphCount = glyphRun->glyphCount;
        if (effect) run.tag = static_cast<Tag *>(effect)->value;
        const UINT32 count = glyphRun->glyphCount;
        // The character of each glyph: the start of its cluster, and the characters after it for the glyphs after the
        // first, as far as the cluster goes.
        std::vector<uint32_t> indices(count, description ? description->textPosition : 0);
        if (description && description->clusterMap) {
            const UINT32 length = description->stringLength;
            UINT32 c = 0;
            while (c < length) {
                UINT32 end = c + 1;
                while (end < length && description->clusterMap[end] == description->clusterMap[c]) end++;
                UINT32 first = description->clusterMap[c];
                UINT32 last = end < length ? description->clusterMap[end] : count;
                for (UINT32 g = first; g < last && g < count; g++) {
                    indices[g] = description->textPosition + c + std::min(g - first, end - c - 1);
                }
                c = end;
            }
        }
        double total = 0;
        for (UINT32 g = 0; g < count; g++) total += glyphRun->glyphAdvances ? glyphRun->glyphAdvances[g] : 0;
        run.left = run.isRightToLeft ? originX - total : originX;
        // From left to right: the glyphs of a run from right to left come last first.
        for (UINT32 k = 0; k < count; k++) {
            UINT32 g = run.isRightToLeft ? count - 1 - k : k;
            line->glyphs.push_back(glyphRun->glyphIndices[g]);
            line->advances.push_back(glyphRun->glyphAdvances ? glyphRun->glyphAdvances[g] : 0);
            float along = glyphRun->glyphOffsets ? glyphRun->glyphOffsets[g].advanceOffset : 0;
            float up = glyphRun->glyphOffsets ? glyphRun->glyphOffsets[g].ascenderOffset : 0;
            line->offsets.push_back(run.isRightToLeft ? -along : along);
            line->offsets.push_back(up);
            line->indices.push_back(indices[g]);
        }
        line->runs.push_back(run);
        return S_OK;
    }
};
}

static bool isHardBreak(uint16_t unit) {
    return unit == 0x0A || unit == 0x0B || unit == 0x0C || unit == 0x0D || unit == 0x85 || unit == 0x2028 || unit == 0x2029;
}

ACTLine *ACTLineCreate(const uint16_t *text, uint32_t length, const ACTSpan *spans, uint32_t spanCount,
                       bool isRightToLeft, const uint16_t *locale) {
    auto line = new ACTLine();
    line->breaks.assign(length, false);
    if (length == 0 || spanCount == 0 || !factory()) return line;
    // A line break would start another line: CoreText keeps it on this one, as the glyph of a space.
    std::wstring units((const wchar_t *)text, length);
    // Line breaks and tabs are laid out as spaces, as CoreText does; their widths are worked out afterwards.
    for (auto &unit : units) if (isHardBreak((uint16_t)unit) || unit == L'\t') unit = L' ';

    wchar_t userLocale[LOCALE_NAME_MAX_LENGTH] = L"en-us";
    if (!locale) GetUserDefaultLocaleName(userLocale, LOCALE_NAME_MAX_LENGTH);
    const wchar_t *localeName = locale ? wide(locale) : userLocale;
    const ACTSpan &first = spans[0];
    ComPtr<IDWriteTextFormat> format;
    if (FAILED(factory()->CreateTextFormat(wide(first.family), nullptr, (DWRITE_FONT_WEIGHT)std::clamp(first.weight, 1, 999),
                                           (DWRITE_FONT_STYLE)std::clamp(first.style, 0, 2), (DWRITE_FONT_STRETCH)std::clamp(first.stretch, 1, 9),
                                           (FLOAT)std::max(first.size, 0.01), localeName, &format))) {
        return line;
    }
    format->SetWordWrapping(DWRITE_WORD_WRAPPING_NO_WRAP);
    format->SetReadingDirection(isRightToLeft ? DWRITE_READING_DIRECTION_RIGHT_TO_LEFT : DWRITE_READING_DIRECTION_LEFT_TO_RIGHT);
    format->SetTextAlignment(DWRITE_TEXT_ALIGNMENT_LEADING);
    ComPtr<IDWriteTextLayout> layout;
    if (FAILED(factory()->CreateTextLayout(units.data(), length, format.Get(), 100000.0f, 100000.0f, &layout))) return line;
    ComPtr<IDWriteTextLayout1> layout1;
    layout.As(&layout1);
    for (uint32_t s = 0; s < spanCount; s++) {
        const ACTSpan &span = spans[s];
        if (span.length == 0 || span.location >= length) continue;
        DWRITE_TEXT_RANGE range = {span.location, std::min(span.length, length - span.location)};
        layout->SetFontFamilyName(wide(span.family), range);
        layout->SetFontWeight((DWRITE_FONT_WEIGHT)std::clamp(span.weight, 1, 999), range);
        layout->SetFontStyle((DWRITE_FONT_STYLE)std::clamp(span.style, 0, 2), range);
        layout->SetFontStretch((DWRITE_FONT_STRETCH)std::clamp(span.stretch, 1, 9), range);
        layout->SetFontSize((FLOAT)std::max(span.size, 0.01), range);
        Tag *tag = new Tag();
        tag->value = span.tag;
        layout->SetDrawingEffect(tag, range);
        tag->Release();
        if (layout1 && span.kern != 0) layout1->SetCharacterSpacing(0, (FLOAT)span.kern, 0, range);
    }
    Capture capture;
    capture.line = line;
    layout->Draw(nullptr, &capture, 0, 0);
    std::stable_sort(line->runs.begin(), line->runs.end(), [](const CapturedRun &a, const CapturedRun &b) { return a.left < b.left; });

    UINT32 clusterCount = 0;
    layout->GetClusterMetrics(nullptr, 0, &clusterCount);
    std::vector<DWRITE_CLUSTER_METRICS> clusters(clusterCount);
    if (clusterCount > 0 && SUCCEEDED(layout->GetClusterMetrics(clusters.data(), clusterCount, &clusterCount))) {
        uint32_t at = 0;
        for (const auto &cluster : clusters) {
            at += cluster.length;
            if (at > 0 && at <= length) line->breaks[at - 1] = cluster.canWrapLineAfter != 0;
        }
    }
    return line;
}

void ACTLineRelease(ACTLine *line) {
    if (!line) return;
    for (auto &run : line->runs) ACTFaceRelease(run.face);
    delete line;
}

uint32_t ACTLineGetRunCount(const ACTLine *line) { return line ? (uint32_t)line->runs.size() : 0; }

void ACTLineGetRun(const ACTLine *line, uint32_t index, ACTRun *run) {
    const CapturedRun &found = line->runs[index];
    *run = {found.face, found.emSize, found.isRightToLeft, found.glyphStart, found.glyphCount, found.left, found.tag};
}

uint32_t ACTLineGetGlyphCount(const ACTLine *line) { return line ? (uint32_t)line->glyphs.size() : 0; }
const uint16_t *ACTLineGetGlyphs(const ACTLine *line) { return line->glyphs.data(); }
const float *ACTLineGetAdvances(const ACTLine *line) { return line->advances.data(); }
const float *ACTLineGetOffsets(const ACTLine *line) { return line->offsets.data(); }
const uint32_t *ACTLineGetStringIndices(const ACTLine *line) { return line->indices.data(); }

void ACTLineGetBreakOpportunities(const ACTLine *line, bool *after) {
    for (size_t i = 0; i < line->breaks.size(); i++) after[i] = line->breaks[i];
}
#endif
