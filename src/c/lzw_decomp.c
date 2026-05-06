#include "lzw_decomp.h"
#include <assert.h>
#include <stdint.h>
#include <stdio.h>

lzw_slice_t lzw_slice_create(size_t len, void *ptr) {
    lzw_slice_t slice;
    slice.len = len;
    slice.ptr = ptr;
    return slice;
}

lzw_decompress_t lzw_create(readfn(read), lzw_slice_t data) {
    lzw_decompress_t value = {data, 0, read};
    lzw_pattern_table_t table = {0, 0};
    value.table = table;
    return value;
}

lzw_slice_t
lzw_pattern_table_get(lzw_pattern_table_t table, readfn(read), uint16_t i) {
    assert(i < table.len);
    uint16_t index = i * 3; // each entry is 3 bytes long
    uint8_t len = read(table.start + index);
    uint16_t off = (uint16_t)read(table.start + index + 1) << 8 |
                   (uint16_t)read(table.start + index + 2);
    void *end = table.start + table.len * 3;
    void *ptr = end + off;
    lzw_slice_t slice = {len, ptr};
    return slice;
}

uint8_t lzw_read8(lzw_decompress_t *d) {
    assert(d->idx < d->data.len);
    return d->read(d->data.ptr + d->idx++);
}

uint16_t lzw_read16(lzw_decompress_t *d) {
    return (uint16_t)lzw_read8(d) << 8 | (uint16_t)lzw_read8(d);
}

void lzw_read_table(lzw_decompress_t *d) {
    uint16_t table_len = lzw_read16(d);
    d->table.len = table_len;
    d->table.start = d->data.ptr + d->idx;

    d->idx += d->table.len * 3;

    void *i = d->table.start;
    void *end = d->table.start + d->table.len * 3;
    for (void *i = d->table.start; i < end; i += 3) {
        uint8_t len = d->read(i);
        uint16_t off = (uint16_t)d->read(i + 1) << 8 | (uint16_t)d->read(i + 2);
    }

    // if table not empty, get the offset of the last item, and skip over it.
    if (d->table.len >= 3) {
        uint8_t len = d->read(d->data.ptr + d->idx - 3);
        uint16_t off = (uint16_t)d->read(d->data.ptr + d->idx - 2) << 8 |
                       (uint16_t)d->read(d->data.ptr + d->idx - 1);
        d->idx += off + len;
    }
}

bool lzw_cont(lzw_decompress_t *d) { return d->idx < d->data.len; }

lzw_slice_t lzw_read(lzw_decompress_t *d) {
    uint16_t value = lzw_read16(d);

    if (value <= 255) {
        lzw_slice_t slice = {
            1,
            d->data.ptr + d->idx - 1,
        };
        return slice;
    }

    return lzw_pattern_table_get(d->table, d->read, value - 256);
}

lzw_byte_iter_t lzw_iter_create(readfn(read), lzw_slice_t data) {
    lzw_slice_t buf = {0, 0};
    lzw_byte_iter_t it = {lzw_create(read, data), buf};
    lzw_read_table(&it.decompress);
    return it;
}

uint8_t lzw_iter_next(lzw_byte_iter_t *it) {
    if (it->buf.len != 0) {
        it->buf.len--;
        return it->decompress.read(it->buf.ptr++);
    }

    assert(lzw_cont(&it->decompress));
    it->buf = lzw_read(&it->decompress);

    it->buf.len--;
    return it->decompress.read(it->buf.ptr++);
}

bool lzw_iter_cont(lzw_byte_iter_t *it) {
    return it->buf.len != 0 || lzw_cont(&it->decompress);
}
