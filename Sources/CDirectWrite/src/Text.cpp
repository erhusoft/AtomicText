#if defined(_WIN32)
#define WIN32_LEAN_AND_MEAN
#define NOMINMAX
#include <windows.h>
#include <dwrite_3.h>
#include <wrl/client.h>
#include <wrl/implements.h>
#include <algorithm>
#include <mutex>
#include <string>
#include <unordered_map>
#include <vector>
#include "../include/CDirectWrite.h"

using Microsoft::WRL::ComPtr;
static_assert(sizeof(wchar_t) == sizeof(uint16_t), "texts are in UTF-16");

static IDWriteFactory *factory() {
    static IDWriteFactory *made = [] {
        IDWriteFactory *made = nullptr;
        DWriteCreateFactory(DWRITE_FACTORY_TYPE_SHARED, __uuidof(IDWriteFactory), (IUnknown **)&made);
        return made;
    }();
    return made;
}

static IDWriteFontCollection *fonts() {
    static IDWriteFontCollection *made = [] {
        IDWriteFontCollection *made = nullptr;
        if (factory()) factory()->GetSystemFontCollection(&made, FALSE);
        return made;
    }();
    return made;
}

namespace {
/// Room for something that is drawn apart.
struct Room : Microsoft::WRL::RuntimeClass<Microsoft::WRL::RuntimeClassFlags<Microsoft::WRL::ClassicCom>, IDWriteInlineObject> {
    DWRITE_INLINE_OBJECT_METRICS metrics = {};
    IFACEMETHOD(Draw)(void *, IDWriteTextRenderer *, FLOAT, FLOAT, BOOL, BOOL, IUnknown *) override { return S_OK; }
    IFACEMETHOD(GetMetrics)(DWRITE_INLINE_OBJECT_METRICS *out) override { *out = metrics; return S_OK; }
    IFACEMETHOD(GetOverhangMetrics)(DWRITE_OVERHANG_METRICS *out) override { *out = {}; return S_OK; }
    IFACEMETHOD(GetBreakConditions)(DWRITE_BREAK_CONDITION *before, DWRITE_BREAK_CONDITION *after) override {
        *before = *after = DWRITE_BREAK_CONDITION_NEUTRAL;
        return S_OK;
    }
};
}

static const wchar_t *wide(const uint16_t *text) { return (const wchar_t *)text; }
static IDWriteTextLayout *text(void *layout) { return (IDWriteTextLayout *)layout; }
static float finite(double value) { return (float)std::min(std::max(value, 0.0), 1e6); }

bool DWHasFamily(const uint16_t *family) {
    UINT32 index = 0;
    BOOL exists = FALSE;
    return fonts() && SUCCEEDED(fonts()->FindFamilyName(wide(family), &index, &exists)) && exists;
}

struct FontMetricsKey {
    std::wstring family;
    int weight;
    int stretch;
    bool isItalic;
    bool operator==(const FontMetricsKey &o) const {
        return weight == o.weight && stretch == o.stretch && isItalic == o.isItalic && family == o.family;
    }
};

struct FontMetricsKeyHash {
    size_t operator()(const FontMetricsKey &k) const {
        size_t h = std::hash<std::wstring>{}(k.family);
        h ^= (size_t)k.weight * 2654435761u + (size_t)k.stretch * 40503u + (k.isItalic ? 1u : 0u);
        return h;
    }
};

struct TextFormatKey {
    std::wstring family;
    int weight;
    int stretch;
    bool isItalic;
    bool wraps;
    uint32_t sizeBits;
    bool operator==(const TextFormatKey &o) const {
        return weight == o.weight && stretch == o.stretch && isItalic == o.isItalic
            && wraps == o.wraps && sizeBits == o.sizeBits && family == o.family;
    }
};

struct TextFormatKeyHash {
    size_t operator()(const TextFormatKey &k) const {
        size_t h = std::hash<std::wstring>{}(k.family);
        h ^= (size_t)k.sizeBits * 2654435761u ^ ((size_t)k.weight << 4) ^ ((size_t)k.stretch << 1) ^ (k.isItalic ? 1u : 0u) ^ (k.wraps ? 2u : 0u);
        return h;
    }
};

static std::mutex g_dwCacheMutex;
static std::unordered_map<FontMetricsKey, DWFontMetrics, FontMetricsKeyHash> g_metricsCache;
static std::unordered_map<TextFormatKey, ComPtr<IDWriteTextFormat>, TextFormatKeyHash> g_formatCache;

static ComPtr<IDWriteTextFormat> cachedFormat(const DWFont *font, bool wraps) {
    float sz = (float)std::max(font->size, 0.01);
    uint32_t sizeBits = 0;
    memcpy(&sizeBits, &sz, sizeof(sizeBits));
    int weight = std::clamp((int)font->weight, 1, 999);
    TextFormatKey key{std::wstring(wide(font->family)), weight, (int)font->stretch, font->isItalic != 0, wraps, sizeBits};
    {
        std::lock_guard<std::mutex> lock(g_dwCacheMutex);
        auto it = g_formatCache.find(key);
        if (it != g_formatCache.end()) return it->second;
    }
    ComPtr<IDWriteTextFormat> format;
    if (!factory() || FAILED(factory()->CreateTextFormat(key.family.c_str(), nullptr, (DWRITE_FONT_WEIGHT)weight,
                                                         key.isItalic ? DWRITE_FONT_STYLE_ITALIC : DWRITE_FONT_STYLE_NORMAL,
                                                         (DWRITE_FONT_STRETCH)key.stretch, sz, L"", &format))) {
        return nullptr;
    }
    format->SetWordWrapping(wraps ? DWRITE_WORD_WRAPPING_WRAP : DWRITE_WORD_WRAPPING_NO_WRAP);
    {
        std::lock_guard<std::mutex> lock(g_dwCacheMutex);
        if (g_formatCache.size() >= 256) g_formatCache.clear();
        g_formatCache.emplace(std::move(key), format);
    }
    return format;
}

DWFontMetrics DWGetFontMetrics(const DWFont *font) {
    DWFontMetrics result = {0.95, 0.25, 0, 0.7, 0.5};
    FontMetricsKey key{std::wstring(wide(font->family)), (int)font->weight, (int)font->stretch, font->isItalic != 0};
    {
        std::lock_guard<std::mutex> lock(g_dwCacheMutex);
        auto it = g_metricsCache.find(key);
        if (it != g_metricsCache.end()) return it->second;
    }
    UINT32 index = 0;
    BOOL exists = FALSE;
    ComPtr<IDWriteFontFamily> family;
    ComPtr<IDWriteFont> found;
    if (!fonts() || FAILED(fonts()->FindFamilyName(key.family.c_str(), &index, &exists)) || !exists || FAILED(fonts()->GetFontFamily(index, &family))
        || FAILED(family->GetFirstMatchingFont((DWRITE_FONT_WEIGHT)key.weight, (DWRITE_FONT_STRETCH)key.stretch,
                                               key.isItalic ? DWRITE_FONT_STYLE_ITALIC : DWRITE_FONT_STYLE_NORMAL, &found))) return result;
    DWRITE_FONT_METRICS metrics;
    found->GetMetrics(&metrics);
    double unit = std::max<UINT16>(metrics.designUnitsPerEm, 1);
    result = {metrics.ascent / unit, metrics.descent / unit, metrics.lineGap / unit, metrics.capHeight / unit, metrics.xHeight / unit};
    {
        std::lock_guard<std::mutex> lock(g_dwCacheMutex);
        if (g_metricsCache.size() >= 256) g_metricsCache.clear();
        g_metricsCache.emplace(std::move(key), result);
    }
    return result;
}

void DWLayoutSetFont(void *layout, const DWFont *font, uint32_t location, uint32_t length) {
    DWRITE_TEXT_RANGE range = {location, length};
    auto t = text(layout);
    t->SetFontFamilyName(wide(font->family), range);
    t->SetFontSize((float)std::max(font->size, 0.01), range);
    t->SetFontWeight((DWRITE_FONT_WEIGHT)std::clamp((int)font->weight, 1, 999), range);
    t->SetFontStyle(font->isItalic ? DWRITE_FONT_STYLE_ITALIC : DWRITE_FONT_STYLE_NORMAL, range);
    t->SetFontStretch((DWRITE_FONT_STRETCH)font->stretch, range);
    t->SetUnderline(font->isUnderlined, range);
    t->SetStrikethrough(font->isStruck, range);
    ComPtr<IDWriteTextLayout1> newer;
    if (font->kerning != 0 && SUCCEEDED(t->QueryInterface(IID_PPV_ARGS(&newer)))) newer->SetCharacterSpacing(0, (float)font->kerning, 0, range);
    if (font->hasEvenDigits || font->hasLowercaseSmallCaps || font->hasUppercaseSmallCaps) {
        ComPtr<IDWriteTypography> typography;
        if (SUCCEEDED(factory()->CreateTypography(&typography))) {
            if (font->hasEvenDigits) typography->AddFontFeature({DWRITE_FONT_FEATURE_TAG_TABULAR_FIGURES, 1});
            if (font->hasLowercaseSmallCaps) typography->AddFontFeature({DWRITE_FONT_FEATURE_TAG_SMALL_CAPITALS, 1});
            if (font->hasUppercaseSmallCaps) typography->AddFontFeature({DWRITE_FONT_FEATURE_TAG_SMALL_CAPITALS_FROM_CAPITALS, 1});
            t->SetTypography(typography.Get(), range);
        }
    }
}

void *DWLayoutCreate(const uint16_t *string, uint32_t length, const DWFont *font, double width, double height, int32_t alignment) {
    bool wraps = width < 1e6;
    ComPtr<IDWriteTextFormat> format = cachedFormat(font, wraps);
    if (!format) return nullptr;
    IDWriteTextLayout *layout = nullptr;
    if (FAILED(factory()->CreateTextLayout(wide(string), length, format.Get(), finite(width), finite(height), &layout))) return nullptr;
    if (alignment != 0) {
        layout->SetTextAlignment(alignment == 1 ? DWRITE_TEXT_ALIGNMENT_TRAILING : DWRITE_TEXT_ALIGNMENT_CENTER);
    }
    // IDWriteTextFormat already carries family, size, weight, style, and stretch; only apply extra range attributes if set.
    if (length > 0) {
        DWRITE_TEXT_RANGE range = {0, length};
        if (font->isUnderlined) layout->SetUnderline(TRUE, range);
        if (font->isStruck) layout->SetStrikethrough(TRUE, range);
        if (font->kerning != 0) {
            ComPtr<IDWriteTextLayout1> newer;
            if (SUCCEEDED(layout->QueryInterface(IID_PPV_ARGS(&newer)))) newer->SetCharacterSpacing(0, (float)font->kerning, 0, range);
        }
        if (font->hasEvenDigits || font->hasLowercaseSmallCaps || font->hasUppercaseSmallCaps) {
            ComPtr<IDWriteTypography> typography;
            if (SUCCEEDED(factory()->CreateTypography(&typography))) {
                if (font->hasEvenDigits) typography->AddFontFeature({DWRITE_FONT_FEATURE_TAG_TABULAR_FIGURES, 1});
                if (font->hasLowercaseSmallCaps) typography->AddFontFeature({DWRITE_FONT_FEATURE_TAG_SMALL_CAPITALS, 1});
                if (font->hasUppercaseSmallCaps) typography->AddFontFeature({DWRITE_FONT_FEATURE_TAG_SMALL_CAPITALS_FROM_CAPITALS, 1});
                layout->SetTypography(typography.Get(), range);
            }
        }
    }
    return layout;
}

void DWLayoutRelease(void *layout) { if (layout) text(layout)->Release(); }

void DWLayoutSetLocale(void *layout, const uint16_t *locale, uint32_t location, uint32_t length) {
    if (layout && locale && length > 0) text(layout)->SetLocaleName(wide(locale), {location, length});
}

void DWLayoutSetObject(void *layout, uint32_t location, double width, double height, double baseline) {
    auto room = Microsoft::WRL::Make<Room>();
    room->metrics = {(float)width, (float)height, (float)baseline, FALSE};
    text(layout)->SetInlineObject(room.Get(), {location, 1});
}

void DWLayoutSetLines(void *layout, double pitch, double baseline) {
    text(layout)->SetLineSpacing(DWRITE_LINE_SPACING_METHOD_UNIFORM, (float)std::max(pitch, 0.01), (float)baseline);
}

void DWLayoutSetEllipsis(void *layout) {
    ComPtr<IDWriteInlineObject> sign;
    DWRITE_TRIMMING trimming = {DWRITE_TRIMMING_GRANULARITY_CHARACTER, 0, 0};
    if (SUCCEEDED(factory()->CreateEllipsisTrimmingSign(text(layout), &sign))) text(layout)->SetTrimming(&trimming, sign.Get());
}

void DWLayoutSetWidth(void *layout, double width) { text(layout)->SetMaxWidth(finite(width)); }
void DWLayoutSetHeight(void *layout, double height) { text(layout)->SetMaxHeight(finite(height)); }

void DWLayoutGetSize(void *layout, double *width, double *height, uint32_t *lines) {
    DWRITE_TEXT_METRICS metrics = {};
    text(layout)->GetMetrics(&metrics);
    *width = metrics.widthIncludingTrailingWhitespace;
    *height = metrics.height;
    *lines = metrics.lineCount;
}

uint32_t DWLayoutGetLines(void *layout, DWLine *lines, uint32_t count) {
    UINT32 all = 0;
    text(layout)->GetLineMetrics(nullptr, 0, &all);
    if (!lines) return all;
    std::vector<DWRITE_LINE_METRICS> found(all);
    if (all) text(layout)->GetLineMetrics(found.data(), all, &all);
    for (UINT32 i = 0; i < std::min(all, count); i++) {
        auto &line = found[i];
        lines[i] = {line.length, line.trailingWhitespaceLength, line.newlineLength, line.height, line.baseline, line.isTrimmed != FALSE};
    }
    return all;
}

uint32_t DWLayoutGetAreas(void *layout, uint32_t location, uint32_t length, DWArea *areas, uint32_t count) {
    UINT32 all = 0;
    text(layout)->HitTestTextRange(location, length, 0, 0, nullptr, 0, &all);
    if (!areas || !all) return all;
    std::vector<DWRITE_HIT_TEST_METRICS> found(all);
    if (FAILED(text(layout)->HitTestTextRange(location, length, 0, 0, found.data(), all, &all))) return 0;
    for (UINT32 i = 0; i < std::min(all, count); i++) {
        auto &area = found[i];
        areas[i] = {area.left, area.top, area.width, area.height, area.textPosition, area.length, (area.bidiLevel & 1) != 0};
    }
    return all;
}

void DWLayoutGetOverhang(void *layout, double *sides) {
    DWRITE_OVERHANG_METRICS metrics = {};
    text(layout)->GetOverhangMetrics(&metrics);
    sides[0] = metrics.left; sides[1] = metrics.top; sides[2] = metrics.right; sides[3] = metrics.bottom;
}
#endif
