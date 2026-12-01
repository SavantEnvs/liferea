/* Fuzz liferea's feed parser: feed_parse() on a downloaded document, exactly as the
   update path hands it over (src/node_providers/feed.c). Reaches the XML/HTML document
   loaders, every syndication format handler (Atom 1.0, RSS 0.9x/1.0/2.0, all ns_*
   namespace handlers, HTML5 and LD+JSON extraction) and the item/metadata/date/
   enclosure code they call. Modelled on src/tests/parse_atom.c.

   FUZZ_FEED_SOURCE selects the subscription URL: an http:// URL for the normal
   feed target, a gopher:// URL for the gopher text-listing target (the gopher
   handler is chosen for non-XML input only when the source is a gopher URL). */
#include "fuzz_common.h"

#include "feed_parser.h"
#include "item.h"
#include "node.h"
#include "subscription.h"

#ifndef FUZZ_FEED_SOURCE
#define FUZZ_FEED_SOURCE "http://localhost/feed.xml"
#endif

int
LLVMFuzzerTestOneInput (const uint8_t *data, size_t size)
{
	fuzz_init ();

	gchar *doc = fuzz_cstring (data, size);
	Node *node = node_new ("feed");
	node_set_subscription (node, subscription_new (NULL, NULL, NULL));
	/* subscription_new(url)/subscription_set_source() also schedule a save of the
	   global feed list, which only exists inside the running application; set the
	   public source field directly instead (subscription_free() releases it). */
	node->subscription->source = g_strdup (FUZZ_FEED_SOURCE);

	/* Feed auto-discovery fetches the discovered link over the network
	   (subscription_update); start past AUTO_DISCOVERY_MAX_REDIRECTS so a
	   non-feed document ends in the HTML extractors instead. */
	node->subscription->autoDiscoveryTries = 100;

	feedParserCtxtPtr ctxt = feed_parser_ctxt_new (node->subscription, doc, strlen (doc));
	feed_parse (ctxt);

	g_free (node_to_json (node));
	for (GList *iter = ctxt->items; iter; iter = iter->next) {
		itemPtr item = (itemPtr)iter->data;
		item->validGuid = FALSE;	/* GUID validation needs the DB (as in the upstream tests) */
		g_free (item_to_json (item));
	}

	g_list_free_full (ctxt->items, g_object_unref);
	ctxt->items = NULL;
	feed_parser_ctxt_free (ctxt);
	g_object_unref (node);
	g_free (doc);
	return 0;
}
