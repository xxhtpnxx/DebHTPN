#ifndef DH_CORE_H
#define DH_CORE_H
#include <stddef.h>

// So sanh phien ban theo luat cua dpkg. <0: a cu hon b, 0: bang, >0: a moi hon.
int dh_version_compare(const char *a, const char *b);

// GitHub doi '~' trong ten file thanh '.', nen "1.0.0~beta2" thanh "1.0.0.beta2".
// Ham nay doi ".beta", ".alpha", ".rc", ".pre", ".dev" ve lai dang co '~'.
void dh_restore_tilde(char *version);

// So ban tren GitHub voi ban dang cai, bo qua khac biet do GitHub doi ky tu.
int dh_release_compare(const char *release, const char *installed);

// Tach "goi_phienban_kientruc.deb". Tra ve 1 neu dung dinh dang.
int dh_parse_deb_name(const char *name, char *pkg, char *ver, char *arch, size_t cap);

// Tim phien ban dang cai trong noi dung file dpkg status. Tra ve 1 neu co cai.
int dh_installed_version(const char *status, const char *pkg, char *ver, size_t cap);

#endif
