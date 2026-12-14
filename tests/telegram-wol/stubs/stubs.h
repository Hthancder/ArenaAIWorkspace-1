#pragma once
#include <cstdint>
#include <cstring>
#include <cstdio>
#include <cstdlib>
#include <cctype>
#include <string>
struct String {
    std::string s;
    String() {}
    String(const char *c) : s(c ? c : "") {}
    String(const std::string &v) : s(v) {}
    String(int64_t v) : s(std::to_string(v)) {}
    String(int v) : s(std::to_string(v)) {}
    const char *c_str() const { return s.c_str(); }
    size_t length() const { return s.size(); }
    bool operator==(const char *o) const { return s == o; }
    char operator[](size_t i) const { return s[i]; }
    void reserve(size_t n) { s.reserve(n); }
    int indexOf(const char *needle) const { return indexOf(needle, 0); }
    int lastIndexOf(const char *needle) const {
        size_t at = s.rfind(needle);
        return at == std::string::npos ? -1 : (int)at;
    }
    int indexOf(const char *needle, size_t from) const {
        if (from >= s.size()) return -1;
        size_t at = s.find(needle, from);
        return at == std::string::npos ? -1 : (int)at;
    }
    String substring(size_t from) const {
        if (from >= s.size()) return String();
        return String(s.substr(from));
    }
    String substring(size_t from, size_t to) const {
        if (from >= s.size() || to <= from) return String();
        if (to > s.size()) to = s.size();
        return String(s.substr(from, to - from));
    }
    String &operator+=(const String &o) {
        s += o.s;
        return *this;
    }
    String &operator+=(const char *o) {
        if (o) s += o;
        return *this;
    }
};
