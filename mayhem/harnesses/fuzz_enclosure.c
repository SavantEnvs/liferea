/* Fuzz liferea's enclosure string decoding (src/enclosure.c): the "enc:" metadata
   format items carry for podcast/media enclosures, plus the to_string round trip.
   Modelled on src/tests/parse_enclosure.c. */
#include "fuzz_common.h"

#include "enclosure.h"

int
LLVMFuzzerTestOneInput (const uint8_t *data, size_t size)
{
	fuzz_init ();

	gchar *s = fuzz_cstring (data, size);

	enclosurePtr enc = enclosure_from_string (s);
	if (enc) {
		g_free (enclosure_to_string (enc));
		enclosure_free (enc);
	}
	g_free (enclosure_get_url (s));

	g_free (s);
	return 0;
}
