// cgo exports char* for string arguments. These inputs are borrowed and read-only.
#include "libDesk.h"
static inline char *prepareIdentity(const char *dir, const char *host) {
    return deskPrepare((char *)dir, (char *)host);
}
static inline char *startServer(const char *dir, const char *host, int control) {
    return deskStart((char *)dir, (char *)host, control);
}
static inline char *offerProfile(const char *dir, const char *profile) {
    return deskOfferProfile((char *)dir, (char *)profile);
}
static inline void setApps(unsigned long long generation, const char *list) {
    deskSetApps(generation, (char *)list);
}
