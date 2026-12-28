#pragma once
// Minimal zero-dependency strict JSON parser -> gta6ui::UiDoc (`gta6_ui_json.hpp`)
// Parses Luau `leonida_ui:render` payloads into `gta6ui::UiDoc` cleanly and safely.

#include "gta6_native_compositor.hpp"

#include <cctype>
#include <cstdlib>
#include <string>
#include <string_view>
#include <unordered_map>
#include <vector>

namespace gta6ui {

struct JVal {
    enum Kind { JNULL, JBOOL, JNUM, JSTR, JARR, JOBJ } kind = JNULL;
    bool b = false;
    double num = 0.0;
    std::string str;
    std::vector<JVal> arr;
    std::unordered_map<std::string, JVal> obj;

    const JVal* get(const char* k) const {
        if (kind != JOBJ) return nullptr;
        auto it = obj.find(k);
        return (it != obj.end()) ? &it->second : nullptr;
    }
    std::string as_str(const std::string& def = {}) const {
        return (kind == JSTR) ? str : def;
    }
    bool as_bool(bool def = false) const {
        return (kind == JBOOL) ? b : def;
    }
    double as_num(double def = 0.0) const {
        return (kind == JNUM) ? num : def;
    }
    int as_int(int def = 0) const {
        return (kind == JNUM) ? static_cast<int>(num) : def;
    }
    uint32_t as_u32(uint32_t def = 0u) const {
        return (kind == JNUM && num >= 0.0) ? static_cast<uint32_t>(num) : def;
    }
};

class JParser {
public:
    explicit JParser(std::string_view s) : s_(s) {}

    bool parse(JVal& out) {
        skip_ws();
        if (!parse_val(out, 0)) return false;
        return true;
    }

private:
    std::string_view s_;
    size_t i_ = 0;

    void skip_ws() {
        while (i_ < s_.size() && std::isspace(static_cast<unsigned char>(s_[i_]))) ++i_;
    }

    bool parse_val(JVal& out, int depth) {
        if (depth > 12) return false;
        skip_ws();
        if (i_ >= s_.size()) return false;
        char c = s_[i_];
        if (c == '"') { out.kind = JVal::JSTR; return parse_str(out.str); }
        if (c == '{') return parse_obj(out, depth + 1);
        if (c == '[') return parse_arr(out, depth + 1);
        if (c == 't' && s_.substr(i_, 4) == "true") { i_ += 4; out.kind = JVal::JBOOL; out.b = true; return true; }
        if (c == 'f' && s_.substr(i_, 5) == "false") { i_ += 5; out.kind = JVal::JBOOL; out.b = false; return true; }
        if (c == 'n' && s_.substr(i_, 4) == "null") { i_ += 4; out.kind = JVal::JNULL; return true; }
        if (c == '-' || std::isdigit(static_cast<unsigned char>(c))) return parse_num(out);
        return false;
    }

    bool parse_str(std::string& out) {
        out.clear();
        if (i_ >= s_.size() || s_[i_] != '"') return false;
        ++i_;
        while (i_ < s_.size()) {
            char c = s_[i_++];
            if (c == '"') return true;
            if (c == '\\' && i_ < s_.size()) {
                char e = s_[i_++];
                switch (e) {
                case '"': out.push_back('"'); break;
                case '\\': out.push_back('\\'); break;
                case '/': out.push_back('/'); break;
                case 'n': out.push_back('\n'); break;
                case 'r': out.push_back('\r'); break;
                case 't': out.push_back('\t'); break;
                case 'u': {
                    if (i_ + 4 <= s_.size()) {
                        unsigned int cp = 0;
                        for (int k = 0; k < 4; ++k) {
                            char h = s_[i_++];
                            cp <<= 4;
                            if (h >= '0' && h <= '9') cp |= (h - '0');
                            else if (h >= 'a' && h <= 'f') cp |= (h - 'a' + 10);
                            else if (h >= 'A' && h <= 'F') cp |= (h - 'A' + 10);
                        }
                        if (cp < 0x80) out.push_back(static_cast<char>(cp));
                        else if (cp < 0x800) {
                            out.push_back(static_cast<char>(0xC0 | (cp >> 6)));
                            out.push_back(static_cast<char>(0x80 | (cp & 0x3F)));
                        } else {
                            out.push_back(static_cast<char>(0xE0 | (cp >> 12)));
                            out.push_back(static_cast<char>(0x80 | ((cp >> 6) & 0x3F)));
                            out.push_back(static_cast<char>(0x80 | (cp & 0x3F)));
                        }
                    }
                    break;
                }
                default: out.push_back(e); break;
                }
            } else {
                out.push_back(c);
            }
        }
        return false;
    }

    bool parse_num(JVal& out) {
        size_t start = i_;
        if (s_[i_] == '-') ++i_;
        while (i_ < s_.size() && (std::isdigit(static_cast<unsigned char>(s_[i_])) || s_[i_] == '.' || s_[i_] == 'e' || s_[i_] == 'E' || s_[i_] == '+' || s_[i_] == '-')) {
            ++i_;
        }
        std::string tmp(s_.substr(start, i_ - start));
        out.kind = JVal::JNUM;
        out.num = std::strtod(tmp.c_str(), nullptr);
        return true;
    }

    bool parse_arr(JVal& out, int depth) {
        out.kind = JVal::JARR;
        ++i_;
        skip_ws();
        if (i_ < s_.size() && s_[i_] == ']') { ++i_; return true; }
        while (i_ < s_.size()) {
            JVal elem;
            if (!parse_val(elem, depth)) return false;
            out.arr.push_back(std::move(elem));
            skip_ws();
            if (i_ >= s_.size()) return false;
            if (s_[i_] == ']') { ++i_; return true; }
            if (s_[i_] != ',') return false;
            ++i_;
        }
        return false;
    }

    bool parse_obj(JVal& out, int depth) {
        out.kind = JVal::JOBJ;
        ++i_;
        skip_ws();
        if (i_ < s_.size() && s_[i_] == '}') { ++i_; return true; }
        while (i_ < s_.size()) {
            skip_ws();
            std::string k;
            if (!parse_str(k)) return false;
            skip_ws();
            if (i_ >= s_.size() || s_[i_] != ':') return false;
            ++i_;
            JVal v;
            if (!parse_val(v, depth)) return false;
            out.obj.emplace(std::move(k), std::move(v));
            skip_ws();
            if (i_ >= s_.size()) return false;
            if (s_[i_] == '}') { ++i_; return true; }
            if (s_[i_] != ',') return false;
            ++i_;
        }
        return false;
    }
};

inline bool parse_ui_doc_json(std::string_view json, UiDoc& doc) {
    JVal root;
    JParser p(json);
    if (!p.parse(root) || root.kind != JVal::JOBJ) return false;

    auto gs = [&](const JVal& o, const char* k, const std::string& d = {}) -> std::string {
        const JVal* v = o.get(k); return v ? v->as_str(d) : d;
    };
    auto gb = [&](const JVal& o, const char* k, bool d = false) -> bool {
        const JVal* v = o.get(k); return v ? v->as_bool(d) : d;
    };
    auto gi = [&](const JVal& o, const char* k, int d = 0) -> int {
        const JVal* v = o.get(k); return v ? v->as_int(d) : d;
    };
    auto gf = [&](const JVal& o, const char* k, float d = 0.0f) -> float {
        const JVal* v = o.get(k); return v ? static_cast<float>(v->as_num(d)) : d;
    };
    auto gu = [&](const JVal& o, const char* k, uint32_t d = 0u) -> uint32_t {
        const JVal* v = o.get(k); return v ? v->as_u32(d) : d;
    };

    doc = UiDoc{};
    doc.mode = gs(root, "mode", "settings");
    doc.opaque_backdrop = gb(root, "opaque", false);
    doc.anim_alpha = gf(root, "alpha", 1.0f);
    doc.title = gs(root, "title");
    doc.tab_idx = gi(root, "tab_idx", 0);
    doc.tab_hover = gi(root, "tab_hover", -1);
    doc.section_head = gs(root, "section_head");
    doc.sub_banner = gs(root, "sub_banner");
    doc.sel_idx = gi(root, "sel_idx", 0);
    doc.scroll_idx = gi(root, "scroll_idx", 0);
    doc.hover_idx = gi(root, "hover_idx", -1);
    doc.sel_num = gi(root, "sel_num", 0);
    doc.total_items = gi(root, "total_items", 0);
    doc.has_balance = gb(root, "has_balance", false);
    doc.buckme_str = gs(root, "buckme_str");
    doc.cash_str = gs(root, "cash_str");
    doc.pay_buckme = gb(root, "pay_buckme", true);
    doc.toast = gs(root, "toast");
    doc.toast_col = gu(root, "toast_col", 0xFD8AB4u);
    doc.footnote = gs(root, "footnote");
    doc.input_mode = gs(root, "input_mode", "kbm");

    if (const JVal* tabs = root.get("tabs"); tabs && tabs->kind == JVal::JARR) {
        for (const auto& t : tabs->arr) doc.tabs.push_back(t.as_str());
    }
    if (const JVal* rows = root.get("rows"); rows && rows->kind == JVal::JARR) {
        doc.rows.reserve(rows->arr.size());
        for (const auto& ro : rows->arr) {
            if (ro.kind != JVal::JOBJ) continue;
            UiRow r;
            r.kind = gs(ro, "kind", "action");
            r.label = gs(ro, "label");
            r.sub = gs(ro, "sub");
            r.val_text = gs(ro, "val_text");
            r.val_col = gu(ro, "val_col", 0u);
            r.accent = gu(ro, "accent", 0u);
            r.bool_val = gb(ro, "bool_val", false);
            r.locked = gb(ro, "locked", false);
            r.slider_frac = gf(ro, "slider_frac", 0.0f);
            r.choice_idx = gi(ro, "choice_idx", 1);
            r.choice_tot = gi(ro, "choice_tot", 1);
            r.grade = gi(ro, "grade", 0);
            r.progress = gi(ro, "progress", 0);
            r.unlocked = gb(ro, "unlocked", false);
            doc.rows.push_back(std::move(r));
        }
    }
    if (const JVal* bi = root.get("bench"); bi && bi->kind == JVal::JOBJ) {
        doc.bench.for_export = gb(*bi, "for_export", false);
        doc.bench.run_idx = gi(*bi, "run_idx", 1);
        doc.bench.run_total = gi(*bi, "run_total", 1);
        doc.bench.timestamp = gs(*bi, "timestamp");
        doc.bench.port_name = gs(*bi, "port_name");
        doc.bench.gpu_name = gs(*bi, "gpu_name");
        doc.bench.resolution = gs(*bi, "resolution");
        doc.bench.settings_brief = gs(*bi, "settings_brief");
        doc.bench.avg_fps = gf(*bi, "avg_fps", 0.0f);
        doc.bench.low1_fps = gf(*bi, "low1_fps", 0.0f);
        doc.bench.low01_fps = gf(*bi, "low01_fps", 0.0f);
        doc.bench.min_fps = gf(*bi, "min_fps", 0.0f);
        doc.bench.max_fps = gf(*bi, "max_fps", 0.0f);
        doc.bench.avg_ms = gf(*bi, "avg_ms", 0.0f);
        doc.bench.total_frames = gi(*bi, "total_frames", 0);
        doc.bench.duration_s = gf(*bi, "duration_s", 0.0f);
        if (const JVal* ps = bi->get("passes"); ps && ps->kind == JVal::JARR) {
            for (const auto& po : ps->arr) {
                if (po.kind != JVal::JOBJ) continue;
                BenchPassVisual pv;
                pv.name = gs(po, "name");
                pv.subtitle = gs(po, "subtitle");
                pv.avg_fps = gf(po, "avg_fps", 0.0f);
                pv.low1_fps = gf(po, "low1_fps", 0.0f);
                pv.low01_fps = gf(po, "low01_fps", 0.0f);
                pv.avg_ms = gf(po, "avg_ms", 0.0f);
                pv.frames = gi(po, "frames", 0);
                doc.bench.passes.push_back(std::move(pv));
            }
        }
    }
    if (const JVal* det = root.get("detail"); det && det->kind == JVal::JOBJ) {
        doc.detail.title = gs(*det, "title");
        doc.detail.body = gs(*det, "body");
        doc.detail.extra_label = gs(*det, "extra_label");
        doc.detail.extra_text = gs(*det, "extra_text");
        doc.detail.box_image = gs(*det, "box_image");
        doc.detail.box_heading = gs(*det, "box_heading");
        doc.detail.box_text = gs(*det, "box_text");
        doc.detail.price_text = gs(*det, "price_text");
        doc.detail.maker_line = gs(*det, "maker_line");
        doc.detail.spec_line1 = gs(*det, "spec_line1");
        doc.detail.spec_line2 = gs(*det, "spec_line2");
        doc.detail.spec_line2_col = gu(*det, "spec_line2_col", 0x4CDA98u);
        if (const JVal* bars = det->get("bars"); bars && bars->kind == JVal::JARR) {
            for (const auto& bo : bars->arr) {
                if (bo.kind != JVal::JOBJ) continue;
                UiBar b;
                b.label = gs(bo, "label");
                b.value = gf(bo, "value", 0.0f);
                b.text = gs(bo, "text");
                b.color = gu(bo, "color", 0xFD8AB4u);
                doc.detail.bars.push_back(std::move(b));
            }
        }
    }
    if (const JVal* hints = root.get("hints"); hints && hints->kind == JVal::JARR) {
        for (const auto& ho : hints->arr) {
            if (ho.kind != JVal::JOBJ) continue;
            UiHint h;
            h.action = gs(ho, "action", "accept");
            h.label = gs(ho, "label");
            h.disabled = gb(ho, "disabled", false);
            doc.hints.push_back(std::move(h));
        }
    }
    return true;
}

} // namespace gta6ui
