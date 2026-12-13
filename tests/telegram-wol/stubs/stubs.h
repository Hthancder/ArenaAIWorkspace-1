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
};
