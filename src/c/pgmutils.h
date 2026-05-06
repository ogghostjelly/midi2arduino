#ifndef HEADER_H_PGM_UTILS
#define HEADER_H_PGM_UTILS

#define PGM_DEF(type, name, ...) PROGMEM const type name[] = {__VA_ARGS__};
#define PGM_PTR(name) (&name[0])
#define PGM_SIZEOF(name) (sizeof(name))

#endif // HEADER_H_PGM_UTILS