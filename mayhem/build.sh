#!/usr/bin/env bash
#
# mayhem/build.sh — build liferea's fuzz harnesses and its own unit-test runner.
#
# Upstream builds one GUI executable with meson (no library target) and requires
# libadwaita >= 1.9; the Debian base ships 1.7, so `meson setup` refuses to configure.
# Every source in upstream's `liferea_sources` (src/meson.build) still compiles against
# the base's GTK4/libadwaita/WebKitGTK -dev packages, so this script compiles that exact
# list (read from src/meson.build, minus nothing) into a static archive and links the
# harnesses and the test runner against it; the linker pulls in only the objects each
# binary references. Two trees: build-fuzz (SANITIZER_FLAGS + DWARF 3 + fuzzer
# coverage) and build-test (normal flags, for mayhem/test.sh).
set -euo pipefail

[ -n "${SOURCE_DATE_EPOCH:-}" ] || unset SOURCE_DATE_EPOCH
: "${SANITIZER_FLAGS=-fsanitize=address,undefined -fno-sanitize-recover=all -fno-omit-frame-pointer}"
# UBSan's -fsanitize=function is relaxed: upstream dispatches every feed-format element
# handler through a GHashTable of loosely typed function pointers (e.g. atom10.c:770 calls
# atom10_parse_feed_author through a pointer of another type), so with halting sanitizers
# the first Atom <author> aborts and the rest of the parser is never reached. ASan and the
# rest of UBSan stay on and halting.
case "$SANITIZER_FLAGS" in *undefined*) SANITIZER_FLAGS="$SANITIZER_FLAGS -fno-sanitize=function" ;; esac
: "${DEBUG_FLAGS:=-g -gdwarf-3}"
: "${CC:=clang}" ; : "${CXX:=clang++}" ; : "${LIB_FUZZING_ENGINE:=-fsanitize=fuzzer}"
: "${MAYHEM_JOBS:=$(nproc)}"
: "${COVERAGE_FLAGS=}"
: "${SRC:=/mayhem}"
export SANITIZER_FLAGS DEBUG_FLAGS CC CXX LIB_FUZZING_ENGINE MAYHEM_JOBS COVERAGE_FLAGS

cd "$SRC"
M="$SRC/mayhem"
OUT="$M/out"
mkdir -p "$OUT"

PKGS="glib-2.0 gio-2.0 gsettings-desktop-schemas gtk4 libadwaita-1 json-glib-1.0 libxml-2.0 libxslt sqlite3 webkitgtk-6.0 libpeas-2 pango fribidi girepository-2.0 dbus-1 libsoup-3.0"
PKG_CFLAGS="$(pkg-config --cflags $PKGS)"
PKG_LIBS="$(pkg-config --libs $PKGS) -lm"

DEFS="-DGETTEXT_PACKAGE=\"liferea\""
# plugins_engine.c calls gi_repository_dup_default() (GLib >= 2.86); older GLib only has
# gi_repository_new(). Plugins are never loaded by the harnesses or the tests.
pkg-config --atleast-version=2.86 girepository-2.0 || DEFS="$DEFS -Dgi_repository_dup_default=gi_repository_new"

# Sources: upstream's liferea_sources list, minus main.c (which starts the GTK app).
mapfile -t SOURCES < <(sed -n "/^liferea_sources = files(/,/^)/p" src/meson.build \
	| grep -o "'[^']*\.c'" | tr -d "'" | grep -vx 'main.c')
[ "${#SOURCES[@]}" -gt 50 ] || { echo "could not read liferea_sources from src/meson.build" >&2; exit 1; }

write_config_h () {
	cat > "$1/config.h" <<'X'
#define ENABLE_NLS 1
#define PACKAGE "liferea"
#define PACKAGE_NAME "liferea"
#define PACKAGE_STRING "liferea 2.0.4"
#define PACKAGE_URL "https://github.com/lwindolf/liferea"
#define PACKAGE_VERSION "2.0.4"
#define VERSION "2.0.4"
#define PACKAGE_DATA_DIR "/usr/share/liferea"
#define PACKAGE_LIB_DIR "/usr/lib/liferea"
#define PACKAGE_LOCALE_DIR "/usr/share/locale"
#define WEB_EXTENSIONS_DIR "/usr/lib/liferea/web-process-extensions"
#define APPLICATION_ID "net.sf.liferea"
#define BUILD_ROOT "/mayhem"
X
}

# build_tree <dir> <cflags...>: compile every source into <dir>/obj and archive <dir>/libliferea.a
build_tree () {
	local dir="$1"; shift
	local cflags="$*"
	mkdir -p "$dir/obj"
	write_config_h "$dir"
	rm -f "$dir/libliferea.a"
	printf '%s\n' "${SOURCES[@]}" | xargs -P "$MAYHEM_JOBS" -I{} sh -c '
		o="$1/obj/$(echo "$2" | tr / _ | sed "s/\.c$/.o/")"
		$CC $3 -w -I"$1" -I"$4" -I"$4/src" $5 $6 -c "$4/src/$2" -o "$o"
	' _ "$dir" {} "$cflags" "$SRC" "$DEFS" "$PKG_CFLAGS"
	ar rcs "$dir/libliferea.a" "$dir"/obj/*.o
}

# 1) Sanitized, coverage-instrumented project build.
FUZZ_CFLAGS="-O1 $SANITIZER_FLAGS $DEBUG_FLAGS -fsanitize=fuzzer-no-link"
build_tree "$M/build-fuzz" "$FUZZ_CFLAGS"

$CXX $SANITIZER_FLAGS $DEBUG_FLAGS -c "$M/lsan_off.cc" -o "$M/build-fuzz/lsan_off.o"
$CC $SANITIZER_FLAGS $DEBUG_FLAGS -c "$STANDALONE_FUZZ_MAIN" -o "$M/build-fuzz/standalone_main.o"

# 2) Harnesses: fuzzer + standalone reproducer each.
build_harness () {
	local name="$1" src="$2"; shift 2
	local hf="-O1 $SANITIZER_FLAGS $DEBUG_FLAGS -I$M/build-fuzz -I$SRC -I$SRC/src -I$M/harnesses $DEFS $PKG_CFLAGS $*"
	$CC $hf -c "$M/harnesses/$src" -o "$M/build-fuzz/$name.o"
	$CXX $SANITIZER_FLAGS $DEBUG_FLAGS $LIB_FUZZING_ENGINE "$M/build-fuzz/$name.o" "$M/build-fuzz/lsan_off.o" \
		"$M/build-fuzz/libliferea.a" $PKG_LIBS -o "$OUT/$name"
	$CXX $SANITIZER_FLAGS $DEBUG_FLAGS "$M/build-fuzz/standalone_main.o" "$M/build-fuzz/$name.o" "$M/build-fuzz/lsan_off.o" \
		"$M/build-fuzz/libliferea.a" $PKG_LIBS -o "$OUT/$name-standalone"
}
build_harness fuzz_feed_parse   fuzz_feed_parse.c
build_harness fuzz_feed_gopher  fuzz_feed_parse.c '-DFUZZ_FEED_SOURCE="gopher://localhost/1/"'
build_harness fuzz_html_discover fuzz_html_discover.c
build_harness fuzz_xhtml        fuzz_xhtml.c
build_harness fuzz_json_api     fuzz_json_api.c
build_harness fuzz_date         fuzz_date.c
build_harness fuzz_enclosure    fuzz_enclosure.c

# 3) Upstream's unit tests (src/tests/*.c, part of liferea_sources) with normal flags,
#    driven by a main() that calls their dispatcher, plus the GSettings schema they need.
build_tree "$M/build-test" "-O1 -g $COVERAGE_FLAGS"
$CC -O1 -g $COVERAGE_FLAGS -I"$SRC/src" -c "$M/harnesses/test_main.c" -o "$M/build-test/test_main.o"
$CC $COVERAGE_FLAGS "$M/build-test/test_main.o" "$M/build-test/libliferea.a" $PKG_LIBS -o "$OUT/liferea-tests"
mkdir -p "$M/build-test/schemas"
glib-compile-schemas --strict --targetdir="$M/build-test/schemas" "$SRC/data"

echo "built: $(ls "$OUT" | tr '\n' ' ')"
