/*
 * Fragment parsing: html5_parser.parse(data, fragment_context=<tag>, fragment_namespace=<ns>, ...).
 * Header (4 bytes): context tag (little-endian u16, mod GUMBO_TAG_LAST+1; GUMBO_TAG_LAST means a full
 * document, as in python-wrapper.c), namespace (mod 3: HTML/SVG/MathML), option flags. The rest is
 * the HTML handed to gumbo_parse_fragment(), then converted to libxml2 like python-wrapper.c does.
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

int LLVMFuzzerTestOneInput(const uint8_t *data, size_t size) {
    if (size < 4) return -1;
    unsigned tagv = (unsigned)data[0] | ((unsigned)data[1] << 8);
    GumboTag ctx = (GumboTag)(tagv % (GUMBO_TAG_LAST + 1));
    /* python-wrapper.c rejects a context that gumbo_tagn_enum() maps to GUMBO_TAG_UNKNOWN. */
    if (ctx == GUMBO_TAG_UNKNOWN) return -1;
    static const GumboNamespaceEnum nss[3] = {GUMBO_NAMESPACE_HTML, GUMBO_NAMESPACE_SVG, GUMBO_NAMESPACE_MATHML};
    GumboNamespaceEnum ns = nss[data[2] % 3];
    uint8_t f = data[3];

    Options opts = {0};
    opts.stack_size = 16 * 1024;
    opts.gumbo_opts = kGumboDefaultOptions;
    opts.gumbo_opts.max_errors = 0;
    opts.gumbo_opts.use_xhtml_rules = (f & 1) != 0;
    opts.namespace_elements = (f & 2) != 0;
    opts.keep_doctype = (f & 4) == 0;
    opts.sanitize_names = (f & 8) == 0;
    opts.line_number_attr = (f & 16) ? "lnum" : NULL;

    const char *buf = (const char *)data + 4;
    size_t len = size - 4;
    GumboOutput *out = gumbo_parse_fragment(&opts.gumbo_opts, buf, len, ctx, ns);
    if (!out) return 0;
    char *errmsg = NULL;
    libxml_doc *doc = convert_gumbo_tree_to_libxml_tree(out, &opts, &errmsg);
    gumbo_destroy_output(out);
    if (doc) free_libxml_doc(doc);
    return 0;
}
