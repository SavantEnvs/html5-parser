/*
 * Full-document pipeline of html5_parser.parse(): gumbo_parse_fragment(..., GUMBO_TAG_LAST, HTML)
 * (== gumbo_parse_with_options) followed by convert_gumbo_tree_to_libxml_tree(), the same calls
 * src/python-wrapper.c and mem-leak-check.c make. Each input is parsed twice: once with the
 * Python wrapper's defaults, once with namespace_elements/sanitize_names/maybe_xhtml/
 * line_number_attr all on. The input buffer is not NUL-terminated (gumbo takes pointer+length).
 */
#include <stddef.h>
#include <stdint.h>
#include <libxml/parser.h>
#include "../../src/as-libxml.h"

int LLVMFuzzerInitialize(int *argc, char ***argv) {
    (void)argc; (void)argv;
    xmlInitParser();
    return 0;
}

static void run(const char *buf, size_t len, Options *opts) {
    GumboOutput *out = gumbo_parse_fragment(&opts->gumbo_opts, buf, len, GUMBO_TAG_LAST, GUMBO_NAMESPACE_HTML);
    if (!out) return;
    char *errmsg = NULL;
    libxml_doc *doc = convert_gumbo_tree_to_libxml_tree(out, opts, &errmsg);
    gumbo_destroy_output(out);
    if (doc) free_libxml_doc(doc);
}

int LLVMFuzzerTestOneInput(const uint8_t *data, size_t size) {
    Options opts = {0};
    opts.stack_size = 16 * 1024;
    opts.gumbo_opts = kGumboDefaultOptions;
    opts.gumbo_opts.max_errors = 0;   /* as python-wrapper.c */
    opts.keep_doctype = 1;
    opts.sanitize_names = 1;
    run((const char *)data, size, &opts);

    Options o2 = {0};
    o2.stack_size = 16 * 1024;
    o2.gumbo_opts = kGumboDefaultOptions;
    o2.gumbo_opts.max_errors = 0;
    o2.gumbo_opts.use_xhtml_rules = 1;
    o2.keep_doctype = 1;
    o2.namespace_elements = 1;
    o2.sanitize_names = 0;
    o2.line_number_attr = "lnum";  /* replaced by an xmlDict pointer inside the call; fresh per input */
    run((const char *)data, size, &o2);
    return 0;
}
