#ifndef HEADER_H_LZW_DECOMP
#define HEADER_H_LZW_DECOMP

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

#define readfn(name) uint8_t (*name)(void *)

/// An 8-bit slice type.
typedef struct LZWSlice {
    size_t len;
    void *ptr;
} lzw_slice_t;

lzw_slice_t lzw_slice_create(size_t len, void *ptr);

/// List of patterns. Compressed data contains short codes that index into this
/// table to get the full pattern.
typedef struct LZWPatternTable {
    uint16_t len;
    void *start;
} lzw_pattern_table_t;

/// LZW Decompressor. Use the `lzw_*` methods.
/// Returns decompressed data as slices.
typedef struct LZWDecompress {
    // Compressed data
    lzw_slice_t data;
    // Cursor index into data
    size_t idx;
    // Function callback to read data.
    // Set to `pgm_read_byte` on arduino and uses a fake pgm when testing.
    readfn(read);
    // Table of pattern codes to patterns
    lzw_pattern_table_t table;
} lzw_decompress_t;

/// Create an LZW decompresser object.
lzw_decompress_t lzw_create(readfn(read), lzw_slice_t data);

/// Read the pattern table.
void lzw_read_table(lzw_decompress_t *d);

/// Should continue. False if EOF.
bool lzw_cont(lzw_decompress_t *d);

/// Read the next chunk of data.
/// Make sure to call `lzw_read_table` before this.
lzw_slice_t lzw_read(lzw_decompress_t *d);

/// Wraps `LZWDecompress` to return bytes one-by-one,
/// instead of whole slices of data. Use the `lzw_iter_*` methods.
typedef struct LZWByteIter {
    lzw_decompress_t decompress;
    lzw_slice_t buf;
} lzw_byte_iter_t;

/// Create an LZW byte iterator object.
lzw_byte_iter_t lzw_iter_create(readfn(read), lzw_slice_t data);

/// Get the next byte in the data stream.
uint8_t lzw_iter_next(lzw_byte_iter_t *it);

/// Should continue. False if EOF.
bool lzw_iter_cont(lzw_byte_iter_t *it);

#endif