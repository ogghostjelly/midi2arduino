#include "test_pgmspaces.c"
#include <assert.h>
#include <stdint.h>
#include <stdio.h>

#define HEADER_H_PGM_UTILS
#define PGM_DEF(type, name, ...) type fake_##name[] = {__VA_ARGS__};
#define PGM_PTR(name)                                                          \
    ((typeof(&fake_##name[0]))test_pgm_ref(#name, (void *)&fake_##name[0]))
#define PGM_SIZEOF(name) (sizeof(fake_##name))

void *test_pgm_ref(char *name, void *real);

#include "../c/pgmspace.h"

#define _BV(bit) (1 << (bit))
#define ISR(name) void ISR_##name()

#define LED_BUILTIN 13
#define LOW 0
#define HIGH 1
#define OUTPUT 0x1
#define F_CPU 16000000L

#define WGM10 0
#define WGM11 1
#define WGM12 3
#define WGM13 4
#define WGM20 0
#define WGM21 1
#define WGM22 3
#define CS10 0
#define CS11 1
#define CS12 2
#define CS20 0
#define CS21 1
#define CS22 2
#define COM2B0 4
#define COM2B1 5
#define COM2A0 6
#define COM2A1 7
#define OCIE1A 1
#define AS2 5
#define EXCLK 6

static uint8_t TCCR1A = 0;
static uint8_t TCCR1B = 0;
static uint8_t TCCR2A = 0;
static uint8_t TCCR2B = 0;
static uint8_t OCR1A = 0;
static uint8_t OCR1B = 0;
static uint8_t OCR2A = 0;
static uint8_t OCR2B = 0;
static uint8_t TIMSK1 = 0;
static uint8_t ASSR = 0;

void pinMode(uint16_t pin, uint16_t output) {}
void cli() {}
void sei() {}
void digitalWrite(uint8_t pin, uint8_t val) {}
void delay(unsigned long ms) {}

#include "../c/c.ino"

static test_pgm_list_t test_pgm_list = {0xffffffff00000000, 0, 0, NULL};

void *test_pgm_ref(char *name, void *real) {
    test_pgm_t *pgm_ptr = test_pgm_list_findname(&test_pgm_list, name);
    if (pgm_ptr != NULL) {
        return (void *)pgm_ptr->fake;
    } else {
        return (void *)test_pgm_list_push(&test_pgm_list, name, real)->fake;
    }
}

uint8_t test_getOCR2A() { return OCR2A; }
uint8_t test_getOCR2B() { return OCR2B; }
unsigned int test_get_SAMPLE_RATE() { return SAMPLE_RATE; }
bool test_synth_cont() { return synth_cont((synth_t *)&synth); };

void test_sanity_check() {
    const uint8_t *audio_data_start = PGM_PTR(audio_data);
    printf("sanity check: audio_data (fake:%p) (real:%p)\n", audio_data_start,
           fake_audio_data);
    for (size_t i = 0; i < PGM_SIZEOF(audio_data); i++) {
        uint8_t pgm = pgm_read_byte(audio_data_start + i);
        assert(pgm == fake_audio_data[i]);
    }

    const uint8_t *frequency_table_start = (uint8_t *)PGM_PTR(frequency_table);
    const uint8_t *fake_frequency_table_ptr = (uint8_t *)&fake_frequency_table;
    printf("sanity check: frequency_table (fake:%p) (real:%p)\n",
           frequency_table_start, fake_frequency_table_ptr);
    for (size_t i = 0; i < PGM_SIZEOF(frequency_table); i++) {
        uint8_t pgm = pgm_read_byte(frequency_table_start + i);
        assert(pgm == fake_frequency_table_ptr[i]);
    }

    const uint8_t *sin_table_start = (uint8_t *)PGM_PTR(sin_table);
    printf("sanity check: sin_table (fake:%p) (real:%p)\n", sin_table_start,
           fake_sin_table);
    for (size_t i = 0; i < PGM_SIZEOF(sin_table); i++) {
        uint8_t pgm = pgm_read_byte(sin_table_start + i);
        assert(pgm == fake_sin_table[i]);
    }

    printf("sanity check: OK\n");
}

uint8_t pgm_read_byte(const void *addr) {
    test_pgm_t *pgm = test_pgm_list_findaddr(&test_pgm_list, (size_t)addr);
    if (pgm == NULL) {
        assert(0 &&
               "Invalid read. PGM address does not exist or is out-of-bounds.");
    }
    return *(uint8_t *)((size_t)addr - pgm->fake + pgm->real);
}

uint16_t pgm_read_word(const void *addr) {
    return (uint16_t)pgm_read_byte(addr + 0) | (uint16_t)pgm_read_byte(addr + 1)
                                                   << 8;
}

uint32_t pgm_read_dword(const void *addr) {
    return (uint32_t)pgm_read_byte(addr + 0) << 0 |
           (uint32_t)pgm_read_byte(addr + 1) << 8 |
           (uint32_t)pgm_read_byte(addr + 2) << 16 |
           (uint32_t)pgm_read_byte(addr + 3) << 24;
}

uint64_t pgm_read_qword(const void *addr) {
    return (uint64_t)pgm_read_byte(addr + 0) << 0 |
           (uint64_t)pgm_read_byte(addr + 1) << 8 |
           (uint64_t)pgm_read_byte(addr + 2) << 16 |
           (uint64_t)pgm_read_byte(addr + 3) << 24 |
           (uint64_t)pgm_read_byte(addr + 4) << 32 |
           (uint64_t)pgm_read_byte(addr + 5) << 40 |
           (uint64_t)pgm_read_byte(addr + 6) << 48 |
           (uint64_t)pgm_read_byte(addr + 7) << 56;
}