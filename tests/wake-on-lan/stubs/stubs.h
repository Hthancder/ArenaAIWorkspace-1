#pragma once
#include <cstdint>
#include <cstring>
#include <cstdio>
#include <string>
#include <cstdlib>

struct String {
    std::string s;
    String() {}
    String(const char *c) : s(c ? c : "") {}
    String(const std::string &v) : s(v) {}
    operator const char *() const { return s.c_str(); }
    const char *c_str() const { return s.c_str(); }
    size_t length() const { return s.size(); }
    bool operator==(const char *o) const { return s == o; }
};

struct IPAddress {
    uint8_t b[4];
    IPAddress() { memset(b, 0, 4); }
    IPAddress(uint32_t le) { memcpy(b, &le, 4); }
    IPAddress(uint8_t a, uint8_t c, uint8_t d, uint8_t e) { b[0]=a;b[1]=c;b[2]=d;b[3]=e; }
    uint8_t &operator[](int i) { return b[i]; }
    uint8_t operator[](int i) const { return b[i]; }
    bool operator==(const IPAddress &o) const { return memcmp(b, o.b, 4) == 0; }
    std::string toString() const { char t[20]; snprintf(t,sizeof(t),"%u.%u.%u.%u",b[0],b[1],b[2],b[3]); return t; }
};

// Arduino String concatenation surface, needed to syntax-check the full .cpp
inline String operator+(const String &a, const String &b) { return String(a.s + b.s); }
inline String operator+(const char *a, const String &b) { return String(std::string(a) + b.s); }
inline String operator+(const String &a, const char *b) { return String(a.s + b); }
inline String operator+(int a, const String &b) { return String(std::to_string(a) + b.s); }
inline String &operator+=(String &a, char c) { a.s += c; return a; }
