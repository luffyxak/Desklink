// cgo exports char* for string arguments. These inputs are borrowed and read-only.
#include "libDesk.h"
static inline char *prepareIdentity(const char *dir, const char *host) {
    return deskPrepare((char *)dir, (char *)host);
}
static inline char *startServer(const char *dir, const char *host, int control) {
    return deskStart((char *)dir, (char *)host, control);
}
