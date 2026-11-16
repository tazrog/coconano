/* The few XRoar services mc6809.c refers to, as stand-ins: the CPU itself
 * needs none of them to run. */
#include "top-config.h"
#include <stdlib.h>
#include <string.h>
#include "part.h"
#include "debug.h"
void *part_new(size_t psize) { void *p = calloc(1, psize); if (!p) abort(); return p; }
const struct debug_feature_type debug_feature_type_uint8, debug_feature_type_uint16,
                                debug_feature_type_code_ptr16;
