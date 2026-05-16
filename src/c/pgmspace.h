#ifndef HEADER_H_PGM_UTILS
#define HEADER_H_PGM_UTILS

#define PGM_DEF(type, name, ...) PROGMEM const type name[] = {__VA_ARGS__};
#define PGM_PTR(name) (&name[0])
#define PGM_SIZEOF(name) (sizeof(name))

#endif // HEADER_H_PGM_UTILS

#ifndef __PGMSPACE_H_
#define __PGMSPACE_H_ 1

#include <stdint.h>

uint8_t pgm_read_byte(const void *addr);
uint16_t pgm_read_word(const void *addr);
uint32_t pgm_read_dword(const void *addr);
uint64_t pgm_read_qword(const void *addr);

#endif /* __PGMSPACE_H_ */