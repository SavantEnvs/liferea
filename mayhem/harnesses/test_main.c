/* Entry point for liferea's own unit tests (the src/tests sources). Upstream runs them as
   `liferea --test <name>` through main.c; this calls the same dispatcher
   (src/tests/test.c run_test) without starting the GTK application. */
#include "tests/test.h"

int
main (int argc, char *argv[])
{
	return run_test (argc, argv);
}
