#include "synth.h"
#include "lzw_decomp.h"
#include "pgmspace.h"

#include <assert.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>

synth_t synth_create(lzw_slice_t data,
                     uint8_t p2_sample_rate,
                     uint16_t *frequency_table,
                     uint8_t *sin_table) {
    synth_t synth;
    synth.it = lzw_iter_create(data);
    synth.frequency_table = frequency_table;
    synth.sin_table = sin_table;
    synth.time = 0;
    synth.p2_sample_rate = p2_sample_rate;
    synth.wait_time = 0;
    return synth;
}

bool synth_cont(synth_t *synth) {
    return synth->wait_time != 0 || lzw_iter_cont(&synth->it);
}

#define GENPWM(dest)                                                           \
    do {                                                                       \
        uint8_t key = synth->notes[synth->notes_idx++];                        \
        if (synth->notes_idx == synth->notes_len) synth->notes_idx = 0;        \
        uint16_t freq = pgm_read_word(&synth->frequency_table[key]);           \
        uint32_t ph = (uint32_t)freq * synth->time * 255;                      \
        /* divide by `2**p2_sample_rate` and then `% 255` */                   \
        uint8_t phase = (ph >> synth->p2_sample_rate) & 0xff;                  \
        dest = pgm_read_byte((void *)&synth->sin_table[phase]);                \
    } while (0)

uint16_t synth_next(synth_t *synth) {
    if (synth->wait_time == 0) {
        if (!lzw_iter_cont(&synth->it)) return 0;

        synth->notes_len = lzw_iter_next(&synth->it);
        synth->notes_idx = 0;
        for (size_t i = 0; i < synth->notes_len; i++) {
            synth->notes[i] = lzw_iter_next(&synth->it);
        }

        synth->wait_time = (uint32_t)lzw_iter_next(&synth->it) << 24 |
                           (uint32_t)lzw_iter_next(&synth->it) << 16 |
                           (uint32_t)lzw_iter_next(&synth->it) << 8 |
                           (uint32_t)lzw_iter_next(&synth->it);
    }

    synth->wait_time--;

    if (synth->notes_len == 0) return 0;
    uint16_t pwm_a;
    uint16_t pwm_b;
    uint16_t pwm_c;
    uint16_t pwm_d;
    GENPWM(pwm_a);
    GENPWM(pwm_b);
    GENPWM(pwm_c);
    GENPWM(pwm_d);
    uint16_t pwm_ab = (pwm_a + pwm_b) >> 1;
    uint16_t pwm_cd = (pwm_c + pwm_d) >> 1;

    synth->time++;
    // synth->time &= (1 << synth->p2_sample_rate) - 1;

    return pwm_ab << 8 | pwm_cd;
}
