#include "DHCore.h"
#include <ctype.h>
#include <stdlib.h>
#include <string.h>

static int order(int c) {
    if (isdigit(c)) return 0;
    if (isalpha(c)) return c;
    if (c == '~') return -1;
    return c ? c + 256 : 0;
}

static int part_compare(const char *a, size_t la, const char *b, size_t lb) {
    const char *ea = a + la, *eb = b + lb;
#define AT(p, e) ((p) < (e) ? (unsigned char)*(p) : 0)
    while (a < ea || b < eb) {
        int first = 0;
        while ((a < ea && !isdigit(AT(a, ea))) || (b < eb && !isdigit(AT(b, eb)))) {
            int ca = order(AT(a, ea)), cb = order(AT(b, eb));
            if (ca != cb) return ca - cb;
            if (a < ea) a++;
            if (b < eb) b++;
        }
        while (AT(a, ea) == '0') a++;
        while (AT(b, eb) == '0') b++;
        while (isdigit(AT(a, ea)) && isdigit(AT(b, eb))) {
            if (!first) first = AT(a, ea) - AT(b, eb);
            a++;
            b++;
        }
        if (isdigit(AT(a, ea))) return 1;
        if (isdigit(AT(b, eb))) return -1;
        if (first) return first;
    }
#undef AT
    return 0;
}

static long split(const char *v, const char **up, size_t *lup, const char **rev, size_t *lrev) {
    long epoch = 0;
    const char *colon = strchr(v, ':');
    if (colon) {
        epoch = strtol(v, NULL, 10);
        v = colon + 1;
    }
    const char *dash = strrchr(v, '-');
    *up = v;
    *lup = dash ? (size_t)(dash - v) : strlen(v);
    *rev = dash ? dash + 1 : "";
    *lrev = strlen(*rev);
    return epoch;
}

int dh_version_compare(const char *a, const char *b) {
    const char *ua, *ub, *ra, *rb;
    size_t lua, lub, lra, lrb;
    long ea = split(a, &ua, &lua, &ra, &lra);
    long eb = split(b, &ub, &lub, &rb, &lrb);
    if (ea != eb) return ea < eb ? -1 : 1;
    int r = part_compare(ua, lua, ub, lub);
    return r ? r : part_compare(ra, lra, rb, lrb);
}

void dh_restore_tilde(char *v) {
    static const char *const words[] = {"alpha", "beta", "rc", "pre", "dev"};
    for (; *v; v++) {
        if (*v != '.') continue;
        for (size_t i = 0; i < sizeof(words) / sizeof(words[0]); i++) {
            if (!strncmp(v + 1, words[i], strlen(words[i]))) *v = '~';
        }
    }
}

static int same_file_version(const char *a, const char *b) {
    for (; *a && *b; a++, b++) {
        int ca = isalnum((unsigned char)*a) || *a == '-' ? *a : '.';
        int cb = isalnum((unsigned char)*b) || *b == '-' ? *b : '.';
        if (ca != cb) return 0;
    }
    return *a == *b;
}

int dh_release_compare(const char *release, const char *installed) {
    char a[256], b[256];
    if (same_file_version(release, installed)) return 0;
    if (strlen(release) >= sizeof(a) || strlen(installed) >= sizeof(b)) return dh_version_compare(release, installed);
    strcpy(a, release);
    strcpy(b, installed);
    dh_restore_tilde(a);
    dh_restore_tilde(b);
    return dh_version_compare(a, b);
}

static int copy_range(char *dst, const char *src, size_t len, size_t cap) {
    if (len == 0 || len >= cap) return 0;
    memcpy(dst, src, len);
    dst[len] = 0;
    return 1;
}

int dh_parse_deb_name(const char *name, char *pkg, char *ver, char *arch, size_t cap) {
    size_t len = strlen(name);
    if (len < 5 || strcmp(name + len - 4, ".deb") != 0) return 0;
    const char *end = name + len - 4;
    const char *first = strchr(name, '_');
    const char *last = strrchr(name, '_');
    if (!first || first == last || last >= end) return 0;
    return copy_range(pkg, name, (size_t)(first - name), cap) &&
           copy_range(ver, first + 1, (size_t)(last - first - 1), cap) &&
           copy_range(arch, last + 1, (size_t)(end - last - 1), cap);
}

int dh_installed_version(const char *status, const char *pkg, char *ver, size_t cap) {
    size_t lp = strlen(pkg);
    int match = 0, installed = 0, have = 0;
    const char *p = status;
    for (;;) {
        const char *nl = strchr(p, '\n');
        size_t len = nl ? (size_t)(nl - p) : strlen(p);
        size_t trimmed = len;
        while (trimmed && (p[trimmed - 1] == '\r' || p[trimmed - 1] == ' ')) trimmed--;
        if (trimmed == 0) {
            if (match && installed && have) return 1;
            match = installed = have = 0;
        } else if (trimmed > 9 && !strncmp(p, "Package: ", 9)) {
            match = trimmed - 9 == lp && !strncmp(p + 9, pkg, lp);
        } else if (trimmed > 8 && !strncmp(p, "Status: ", 8)) {
            installed = trimmed >= 13 && !strncmp(p + trimmed - 13, " ok installed", 13);
        } else if (match && trimmed > 9 && !strncmp(p, "Version: ", 9)) {
            have = copy_range(ver, p + 9, trimmed - 9, cap);
        }
        if (!nl) break;
        p = nl + 1;
    }
    return match && installed && have;
}
