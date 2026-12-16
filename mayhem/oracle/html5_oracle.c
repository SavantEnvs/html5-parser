/*
 * Functional oracle for mayhem/test.sh: parse an HTML file the way html5_parser.parse() does
 * (gumbo_parse_fragment + convert_gumbo_tree_to_libxml_tree), serialize the libxml2 tree, and
 * print it together with the root node name and the Gumbo parse-error count. test.sh diffs this
 * output against committed golden files.
 *
 * usage: html5_oracle <file.html> [context-tag|-] [html|svg|mathml] [flags]
 *   flags: any of x (maybe_xhtml) n (namespace_elements) d (drop doctype) s (no sanitize_names)
 *          l (line_number_attr="lnum")
 */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <libxml/parser.h>
#include <libxml/tree.h>
#include "../../src/as-libxml.h"

int main(int argc, char **argv) {
    if (argc < 2) { fprintf(stderr, "usage: %s file [ctx] [ns] [flags]\n", argv[0]); return 2; }
    FILE *f = fopen(argv[1], "rb");
    if (!f) { perror(argv[1]); return 2; }
    char *buf = NULL; size_t len = 0, cap = 0, n;
    char tmp[4096];
    while ((n = fread(tmp, 1, sizeof tmp, f)) > 0) {
        if (len + n > cap) { cap = (len + n) * 2; buf = realloc(buf, cap); if (!buf) return 2; }
        memcpy(buf + len, tmp, n); len += n;
    }
    fclose(f);

    GumboTag ctx = GUMBO_TAG_LAST;
    if (argc > 2 && strcmp(argv[2], "-") != 0) {
        ctx = gumbo_tagn_enum(argv[2], (unsigned)strlen(argv[2]));
        if (ctx == GUMBO_TAG_UNKNOWN) { fprintf(stderr, "unknown context tag %s\n", argv[2]); return 2; }
    }
    GumboNamespaceEnum ns = GUMBO_NAMESPACE_HTML;
    if (argc > 3) {
        if (!strcmp(argv[3], "svg")) ns = GUMBO_NAMESPACE_SVG;
        else if (!strcmp(argv[3], "mathml")) ns = GUMBO_NAMESPACE_MATHML;
    }
    const char *fl = argc > 4 ? argv[4] : "";

    Options opts = {0};
    opts.stack_size = 16 * 1024;
    opts.gumbo_opts = kGumboDefaultOptions;
    opts.gumbo_opts.max_errors = -1;
    opts.gumbo_opts.use_xhtml_rules = strchr(fl, 'x') != NULL;
    opts.namespace_elements = strchr(fl, 'n') != NULL;
    opts.keep_doctype = strchr(fl, 'd') == NULL;
    opts.sanitize_names = strchr(fl, 's') == NULL;
    opts.line_number_attr = strchr(fl, 'l') ? "lnum" : NULL;

    xmlInitParser();
    GumboOutput *out = gumbo_parse_fragment(&opts.gumbo_opts, buf, len, ctx, ns);
    if (!out) { fprintf(stderr, "gumbo returned NULL\n"); return 1; }
    unsigned nerr = out->errors.length;
    char *errmsg = NULL;
    xmlDocPtr doc = (xmlDocPtr)convert_gumbo_tree_to_libxml_tree(out, &opts, &errmsg);
    gumbo_destroy_output(out);
    if (!doc) { fprintf(stderr, "conversion failed: %s\n", errmsg ? errmsg : "(oom)"); return 1; }
    xmlNodePtr root = xmlDocGetRootElement(doc);
    printf("root: %s\n", root ? (const char *)root->name : "(none)");
    printf("errors: %u\n", nerr);
    xmlChar *mem = NULL; int sz = 0;
    xmlDocDumpFormatMemoryEnc(doc, &mem, &sz, "UTF-8", 0);
    fwrite(mem, 1, (size_t)sz, stdout);
    xmlFree(mem);
    free_libxml_doc(doc);
    free(buf);
    return 0;
}
