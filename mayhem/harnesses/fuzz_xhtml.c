/* Fuzz liferea's (X)HTML content handling (src/xml.c): the DHTML stripper applied to
   item descriptions, XHTML extraction/re-serialisation, well-formedness check and the
   un-markup helpers used for titles. Modelled on src/tests/parse_xml.c. */
#include "fuzz_common.h"

int
LLVMFuzzerTestOneInput (const uint8_t *data, size_t size)
{
	fuzz_init ();

	/* Every caller of these helpers passes text that came out of libxml2 (e.g.
	   src/metadata.c:215 via xhtml_extract), which is always UTF-8, so the input is made
	   valid UTF-8 first. Raw bytes would only exercise xhtml_regex()'s error path: on
	   invalid UTF-8 g_regex_replace_literal() returns NULL and the next stripper gets
	   that NULL (src/xml.c:272), a critical that fires before anything else runs. */
	gchar *raw = fuzz_cstring (data, size);
	gchar *s = g_utf8_make_valid (raw, -1);
	g_free (raw);

	g_free (xhtml_strip_dhtml (s));
	g_free (xhtml_extract_from_string (s, "http://localhost/"));
	(void)xhtml_is_well_formed (s);
	g_free (unhtmlize (g_strdup (s)));
	g_free (unxmlize (g_strdup (s)));

	g_free (s);
	return 0;
}
