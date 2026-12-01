/* Shared setup for the liferea fuzz harnesses (mayhem integration, not upstream code). */
#ifndef LIFEREA_FUZZ_COMMON_H
#define LIFEREA_FUZZ_COMMON_H

#include <stdint.h>
#include <stddef.h>
#include <stdlib.h>
#include <string.h>
#include <glib.h>

#include "xml.h"

/* Liferea treats downloaded documents as C strings (feed_parse() runs strstr() on
   ctxt->data, the html/xml helpers take const gchar*), so every harness hands the
   parser a NUL-terminated copy of the input. */
static inline gchar *
fuzz_cstring (const uint8_t *data, size_t size)
{
	return g_strndup ((const gchar *)data, size);
}

/* One-time process setup. GSettings is pointed at the in-memory backend so no
   code path can reach a user's dconf; the parsers keep no other global state that
   an input can change (xml_init only registers the libxml2 error handler and the
   feed handler list is built once and read-only afterwards).

   GLib/json-glib CRITICALs are made fatal: each one is liferea passing NULL or a
   wrong-typed JSON node into a library function (a g_return_if_fail precondition
   violation). Left non-fatal they only print and the input runs to completion, which
   Mayhem reports as backtrace-less "Uncategorized" defects; fatal, they abort with the
   liferea frame that broke the contract on the stack. abort() rather than
   g_log_set_always_fatal(): GLib's fatal path raises SIGTRAP, which libFuzzer does not
   catch, so no stack would be printed. */
/* A harness may define FUZZ_TOLERATED_CRITICAL(domain, msg) to name the criticals
   upstream relies on by design (each with the call site that handles the NULL result);
   those are dropped silently, every other critical still aborts. */
static void
fuzz_log_handler (const gchar *domain, GLogLevelFlags level, const gchar *msg, gpointer data)
{
#ifdef FUZZ_TOLERATED_CRITICAL
	if ((level & G_LOG_LEVEL_CRITICAL) && FUZZ_TOLERATED_CRITICAL (domain, msg))
		return;
#endif
	g_log_default_handler (domain, level, msg, data);
	if (level & G_LOG_LEVEL_CRITICAL)
		abort ();
}

static inline void
fuzz_init (void)
{
	static gboolean done = FALSE;
	if (done)
		return;
	done = TRUE;
	g_log_set_default_handler (fuzz_log_handler, NULL);
	g_setenv ("GSETTINGS_BACKEND", "memory", FALSE);
	xml_init ();
}

#endif
