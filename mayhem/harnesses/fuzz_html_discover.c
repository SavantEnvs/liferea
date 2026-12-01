/* Fuzz liferea's HTML link discovery (src/html.c): feed auto-discovery, blogroll
   (OPML link) discovery and favicon discovery on a downloaded web page, as used when
   a user subscribes to a page URL. Modelled on src/tests/parse_html.c. */
#include "fuzz_common.h"

#include "html.h"

int
LLVMFuzzerTestOneInput (const uint8_t *data, size_t size)
{
	fuzz_init ();

	gchar *page = fuzz_cstring (data, size);
	const gchar *base = "http://localhost/dir/page.html";

	g_slist_free_full (html_auto_discover_feed (page, base), g_free);
	g_free (html_auto_discover_blogroll (page, base));
	g_slist_free_full (html_discover_favicon (page, base), g_free);

	g_free (page);
	return 0;
}
