/* Fuzz liferea's JSON item mapper (src/node_sources/json_api_mapper.c), which turns a
   remote sync server's JSON response (Google Reader API, Reedah, TheOldReader) into
   items. The mapping is the one src/node_sources/google_source_feed.c uses. */
/* Criticals stay fatal (fuzz_common.h) except the ones upstream handles by design on this
   path, all caused by a key or root that is missing or not of the expected type:
   - json_node_get_object() on a non-object/NULL node, called only from src/json.c:29/46/63/80,
     each followed by `if (!obj) return NULL/0/FALSE;`;
   - json_node_get_array() / json_array_get_elements() on the NULL that json_get_node()
     returns when the "items" root is absent (src/node_sources/json_api_mapper.c:124-125);
     both return NULL and the item loop then does not run. Without this every document
     that is not {"items": [...]} -- including the empty input libFuzzer runs first --
     would abort. Those are the only call sites of the three functions this harness reaches.
   Any other critical aborts. */
#define FUZZ_TOLERATED_CRITICAL(domain, msg) \
	(g_strcmp0 ((domain), "Json") == 0 && \
	 (g_str_has_prefix ((msg), "json_node_get_object: ") || \
	  g_str_has_prefix ((msg), "json_node_get_array: ") || \
	  g_str_has_prefix ((msg), "json_array_get_elements: ")))
#include "fuzz_common.h"

#include "item.h"
#include "node_sources/json_api_mapper.h"

#include <json-glib/json-glib.h>

int
LLVMFuzzerTestOneInput (const uint8_t *data, size_t size)
{
	fuzz_init ();

	gchar *json = fuzz_cstring (data, size);
	jsonApiMapping mapping = {
		.id = "id",
		.title = "title",
		.link = NULL,
		.description = "summary/content",
		.read = "read",
		.updated = "updated",
		.author = "author",
		.flag = "marked",
		.xhtml = TRUE,
		.negateRead = TRUE,
	};

	/* Documents json-glib cannot parse are not handed on: for them json_api_get_items()
	   runs no liferea code past json_parser_load_from_data() (src/node_sources/
	   json_api_mapper.c:123, the else branch is a debug() line) but leaks its JsonParser
	   (no g_object_unref on that branch), ~140 bytes per input, which grows libFuzzer's
	   RSS past its 2 GB limit within minutes and turns into an out-of-memory "defect".
	   Every parseable document goes through json_api_get_items() unchanged. */
	JsonParser *probe = json_parser_new ();
	gboolean parses = json_parser_load_from_data (probe, json, -1, NULL);
	g_object_unref (probe);
	if (!parses) {
		g_free (json);
		return 0;
	}

	GList *items = json_api_get_items (json, "items", &mapping, NULL);
	for (GList *iter = items; iter; iter = iter->next) {
		itemPtr item = (itemPtr)iter->data;
		item->validGuid = FALSE;
		g_free (item_to_json (item));
	}
	g_list_free_full (items, g_object_unref);

	g_free (json);
	return 0;
}
