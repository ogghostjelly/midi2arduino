#include "synth.h"
#include "lzw_decomp.h"

#include <assert.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>

synth_t synth_create(readfn(read),
                     lzw_slice_t data,
                     uint8_t p2_sample_rate,
                     uint16_t *frequency_table,
                     uint8_t *sin_table) {
    synth_t synth;
    synth.read = read;
    synth.it = lzw_iter_create(read, data);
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

uint8_t generate_pwm(synth_t *synth, uint8_t key) {
    void *p = &synth->frequency_table[key];
    uint16_t freq = (uint16_t)synth->read(p) | (uint16_t)synth->read(p + 1)
                                                   << 8;
    uint32_t ph = (uint32_t)freq * synth->time * 255;
    //  divide by `2**p2_sample_rate` and then `% 255`
    uint8_t phase = (ph >> synth->p2_sample_rate) & 0xff;
    uint8_t value = synth->read((void *)&synth->sin_table[phase & ~(1 << 7)]);
    if ((phase & 1 << 7) != 0) value = 128 - (value - 128);
    return value;
}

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
    uint16_t pwm_a = generate_pwm(synth, synth->notes[synth->notes_idx++]);
    if (synth->notes_idx == synth->notes_len) synth->notes_idx = 0;
    uint16_t pwm_b = generate_pwm(synth, synth->notes[synth->notes_idx++]);
    if (synth->notes_idx == synth->notes_len) synth->notes_idx = 0;

    synth->time++;
    // synth->time &= (1 << synth->p2_sample_rate) - 1;

    return pwm_a << 8 | pwm_b;
}
