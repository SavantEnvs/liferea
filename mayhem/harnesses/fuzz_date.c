/* Fuzz liferea's hand-written RFC822 and ISO8601 date parsers (src/date.c), applied to
   every pubDate/updated/dc:date value of a downloaded feed. Modelled on
   src/tests/parse_date.c. */
#include "fuzz_common.h"

#include "date.h"

int
LLVMFuzzerTestOneInput (const uint8_t *data, size_t size)
{
	fuzz_init ();

	gchar *s = fuzz_cstring (data, size);
	gint64 t;

	t = date_parse_RFC822 (s);
	if (t > 0)
		g_free (date_format_rfc822_en_gmt (t));
	t = date_parse_ISO8601 (s);
	if (t > 0)
		g_free (date_format_rfc822_en_gmt (t));

	g_free (s);
	return 0;
}
