#ifndef HEADER_H_SYNTH
#define HEADER_H_SYNTH

#include "lzw_decomp.h"
#include <stdint.h>
#include <stdio.h>

typedef struct Synth {
    readfn(read);
    lzw_byte_iter_t it;
    uint16_t *frequency_table;
    uint8_t *sin_table;
    uint16_t time;
    uint8_t p2_sample_rate;
    uint32_t wait_time;
    uint8_t notes[128];
    uint8_t notes_len;
    uint8_t notes_idx;
} synth_t;

synth_t synth_create(readfn(read),
                     lzw_slice_t data,
                     uint8_t p2_sample_rate,
                     uint16_t *frequency_table,
                     uint8_t *sin_table);

bool synth_cont(synth_t *synth);

uint16_t synth_next(synth_t *synth);

#endif