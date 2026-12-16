/*
 * The Gumbo HTML5 parser alone (gumbo/ only, no libxml2), with error collection on
 * (max_errors = -1) so gumbo/error.c records every parse error. HTML rules, then XHTML rules.
 */
#include <stddef.h>
#include <stdint.h>
#include "../../gumbo/gumbo.h"

int LLVMFuzzerTestOneInput(const uint8_t *data, size_t size) {
    GumboOptions o = kGumboDefaultOptions;
    o.max_errors = -1;
    GumboOutput *out = gumbo_parse_with_options(&o, (const char *)data, size);
    if (out) gumbo_destroy_output(out);
    o.use_xhtml_rules = 1;
    out = gumbo_parse_with_options(&o, (const char *)data, size);
    if (out) gumbo_destroy_output(out);
    return 0;
}
