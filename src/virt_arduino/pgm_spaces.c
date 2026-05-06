#include <assert.h>
#include <stddef.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

const size_t TEST_PGM_SIZE = 32 * 1024;

typedef struct TestPGM {
    char *name;
    size_t real;
    size_t fake;
} test_pgm_t;

typedef struct TestPGMList {
    size_t next_fake_addr;
    size_t len;
    size_t capacity;
    test_pgm_t *ptr;
} test_pgm_list_t;

test_pgm_t *test_pgm_list_findname(test_pgm_list_t *pgm_list, char *name) {
    for (size_t i = 0; i < pgm_list->len; i++) {
        if (strcmp(pgm_list->ptr[i].name, name) == 0) {
            return &pgm_list->ptr[i];
        }
    }
    return NULL;
}

test_pgm_t *test_pgm_list_findaddr(test_pgm_list_t *pgm_list, size_t addr) {
    // Binary search would be a better way to do this,
    // but it's too complex for testing framework that's suppose to be easy to
    // maintain.
    for (size_t i = 0; i < pgm_list->len; i++) {
        size_t start = pgm_list->ptr[i].fake;
        size_t end = start + TEST_PGM_SIZE;
        if (addr >= start && addr < end) {
            return &pgm_list->ptr[i];
        }
    }
    return NULL;
}

test_pgm_t *
test_pgm_list_push(test_pgm_list_t *pgm_list, char *name, void *real) {
    if (pgm_list->len == pgm_list->capacity) {
        pgm_list->capacity =
            pgm_list->capacity != 0 ? pgm_list->capacity * 2 : 8;

        test_pgm_t *new_ptr = malloc(sizeof(test_pgm_t) * pgm_list->capacity);
        if (pgm_list->ptr != NULL) {
            memcpy(new_ptr, pgm_list->ptr, sizeof(test_pgm_t) * pgm_list->len);
        }
        pgm_list->ptr = new_ptr;
    }

    test_pgm_t *ptr = &pgm_list->ptr[pgm_list->len];
    ptr->name = name;
    ptr->real = (size_t)real;
    ptr->fake = pgm_list->next_fake_addr;

    pgm_list->next_fake_addr += TEST_PGM_SIZE;
    pgm_list->len++;

    return ptr;
}