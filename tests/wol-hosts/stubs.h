#pragma once
// Minimal Arduino surface for the host test of wol_hosts.cpp.
#include <string>
#include <cstdio>
#include <cstring>
#include <cstdint>
#include <cstddef>

struct String {
    std::string s;
    String() {}
    String(const char *c) : s(c ? c : "") {}
    String(const std::string &v) : s(v) {}
    operator const char *() const { return s.c_str(); }
    const char *c_str() const { return s.c_str(); }
    size_t length() const { return s.size(); }
    char operator[](size_t i) const { return s[i]; }
    size_t write(char c) { s += c; return 1; }
    size_t write(const char *p, size_t n) { s.append(p, n); return n; }
    size_t write(const unsigned char *p, size_t n) { s.append((const char *)p, n); return n; }
};
inline String operator+(const String &a, const String &b) { return String(a.s + b.s); }
inline String operator+(const String &a, const char *b) { return String(a.s + b); }
inline String operator+(const char *a, const String &b) { return String(std::string(a) + b.s); }
inline String operator+(const String &a, int b) { return String(a.s + std::to_string(b)); }
inline String &operator+=(String &a, const char *b) { a.s += b; return a; }
inline String &operator+=(String &a, const String &b) { a.s += b.s; return a; }
inline bool operator==(const String &a, const char *b) { return a.s == (b ? b : ""); }
