#include <stddef.h>
#include <stdint.h>
#include <emscripten/emscripten.h>

int32_t add(int32_t a, int32_t b) { return a + b; }

int64_t sum(const int32_t *xs, size_t n) {
    int64_t s = 0;
    for (size_t i = 0; i < n; i++) s += xs[i];
    return s;
}

// calls a function of Emscripten's JavaScript
double now_ms(void) { return emscripten_date_now(); }
