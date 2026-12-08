#!/usr/bin/env bash
# Named steps for a live demo: the command line edits the XTXP logo and the
# browser shows each edit as it lands. Every step is one `xtxp-muppet edit`
# (printed before it runs), so the audience sees the real command.
#
#   scripts/demo.sh [--local] [--doc NAME] STEP [ARGS]
#
# Steps:
#   check            preflight: the host answers, the page loads, the document
#                    has the logo's shape; prints the page URL
#   url              prints the page URL (and opens it on macOS)
#   seed             seeds the document with the logo, if it's empty
#   tree             the node paths, as `xtxp-muppet show --tree` prints them
#   bg COLOR         the background, e.g. bg '#111827' or bg tomato
#   cross COLOR      the cross's colour
#   x COLOR          both X's colour
#   spin DEGREES     turns the cross: spin 45 makes the + an x
#   wide WIDTH       the cross's stroke width (the logo has 9.9)
#   add              adds a yellow dot, top right
#   drop             removes everything added after the logo's own three parts
#   tui              opens xtxp-tui on the document
#   orbit            runs xtxp-orbit (Ctrl-C to stop; then `reset`)
#   reset            puts every attribute back to the seed's (also undoing
#                    drags from the phone or xtxp-tui) and drops extras
#
#   --local          uses the Worker from scripts/try-worker.sh (127.0.0.1:8787)
#                    instead of the live one
#   --ysweet         uses scripts/try-it.sh --browser instead: y-sweet on
#                    localhost:8080, the page on localhost:3000, document `logo`
#                    (no wasm or rustup needed; build it before you need it)
#   --doc NAME       another document (default xtxp-logo)
#
# XTXP_SERVER overrides the host, e.g. XTXP_SERVER=https://xtxp-worker.example.workers.dev
set -euo pipefail

cd "$(dirname "$0")/.."

SERVER=${XTXP_SERVER:-https://xtxp-worker.campey.workers.dev}
DOC=xtxp-logo
PAGE=
while [ $# -gt 0 ]; do
    case "$1" in
        --local) SERVER=http://127.0.0.1:8787; shift ;;
        --ysweet) SERVER=localhost:8080; DOC=logo; PAGE=http://localhost:3000/; shift ;;
        --doc) DOC=$2; shift 2 ;;
        *) break ;;
    esac
done
STEP=${1:-}
shift || true

MUPPET=target/release/xtxp-muppet
if [ ! -x "$MUPPET" ]; then
    echo "Building xtxp-muppet, xtxp-tui and xtxp-orbit (once)..."
    cargo build --release -q -p xtxp-muppet -p xtxp-tui -p xtxp-orbit
fi

PAGE=${PAGE:-"${SERVER%/}/d/$DOC/"}
LOGO=crates/xmesh/tests/fixtures/xtxp-logo.svg

# The logo's paths: / svg, 0 style, 1 rect (background), 2 g, 2/0 the cross,
# 2/1 the left X, 2/2 the right X, 2/3 the p.
BG=1
CROSS=2/0
LEFT=2/1
RIGHT=2/2
CROSS_TRANSFORM="translate(32 0) rotate(45) scale(.606)"

# Shows a command as you'd type it: words with spaces or shell characters quoted.
say() {
    local out="" w
    for w in "$@"; do
        if [[ "$w" =~ ^[A-Za-z0-9_./:,=@+-]+$ ]]; then out+=" $w"; else out+=" '$w'"; fi
    done
    printf '\033[2m$%s\033[0m\n' "$out"
}

edit() {
    say xtxp-muppet edit "$DOC" "$@"
    "$MUPPET" --server "$SERVER" edit "$DOC" "$@" >/dev/null
}

need() {
    if [ -z "${1:-}" ]; then
        echo "$STEP needs a value; see the top of $0." >&2
        exit 2
    fi
}

# The tree the steps' paths assume, as `show --tree` prints its first 14 rows.
EXPECTED_TREE='/ <svg>
0 <style>
0/0 TEXT
1 <rect>
2 <g>
2/0 <path>
2/1 <g>
2/1/0 <path>
2/1/1 <path>
2/1/2 <path>
2/2 <g>
2/2/0 <path>
2/2/1 <path>
2/2/2 <path>
2/3 <path>'

shape() {
    "$MUPPET" --server "$SERVER" show "$DOC" --tree \
        | awk '{ if ($2 ~ /^</) print $1, $2; else print $1, "TEXT" }' \
        | head -15
}

# Removes the root's children after the logo's own three (style, rect, g).
drop_extras() {
    local n i ops=()
    n=$("$MUPPET" --server "$SERVER" show "$DOC" --tree | grep -cE '^[0-9]+ ')
    if [ "$n" -le 3 ]; then
        echo "Nothing to drop."
        return
    fi
    for ((i = n - 1; i >= 3; i--)); do
        [ ${#ops[@]} -gt 0 ] && ops+=(",")
        ops+=(remove "$i")
    done
    edit "${ops[@]}"
}

case "$STEP" in
    check)
        echo "Host:     $SERVER"
        echo "Document: $DOC"
        start=$(date +%s)
        if ! got=$(shape 2>&1); then
            if echo "$got" | grep -q "found 0"; then
                echo "FAIL  the document is empty: run '$0 --doc $DOC seed'" >&2
                exit 1
            fi
            echo "FAIL  the muppet couldn't sync: $got" >&2
            exit 1
        fi
        echo "ok    the muppet synced in $(( $(date +%s) - start )) s"
        if [ "$got" = "$EXPECTED_TREE" ]; then
            echo "ok    the document has the logo's shape"
        elif [ -z "$got" ] || [ "$got" = "/ <svg>" ]; then
            echo "FAIL  the document is empty: run '$0 --doc $DOC seed'" >&2
            exit 1
        else
            echo "FAIL  the document isn't the logo's shape, so the steps' paths would miss." >&2
            echo "      Try '$0 drop', or use a fresh one: '$0 --doc demo$(date +%d%H%M) seed'." >&2
            exit 1
        fi
        code=$(curl -s -o /dev/null -w '%{http_code}' --max-time 10 "$PAGE?live=refresh" || true)
        if [ "$code" = 200 ] || [ "$code" = 304 ]; then
            echo "ok    the page loads"
        else
            echo "FAIL  the page answered '$code': $PAGE" >&2
            exit 1
        fi
        echo
        echo "Open: $PAGE"
        ;;
    url)
        echo "$PAGE"
        if command -v open >/dev/null 2>&1; then open "$PAGE"; fi
        ;;
    seed)
        if out=$("$MUPPET" --server "$SERVER" init "$LOGO" --doc "$DOC" 2>&1); then
            echo "Seeded '$DOC' with the logo. Open: $PAGE"
        elif echo "$out" | grep -q "already has content"; then
            echo "'$DOC' already has content; keeping it. Open: $PAGE"
        else
            echo "$out" >&2
            exit 1
        fi
        ;;
    tree)
        say xtxp-muppet show "$DOC" --tree
        "$MUPPET" --server "$SERVER" show "$DOC" --tree
        ;;
    bg) need "${1:-}"; edit set-attr "$BG" fill "$1" ;;
    cross)
        need "${1:-}"
        edit set-attr "$CROSS" style "stroke:$1"
        ;;
    x)
        need "${1:-}"
        edit set-attr "$LEFT" style "stroke:$1" , set-attr "$RIGHT" style "stroke:$1"
        ;;
    spin)
        need "${1:-}"
        edit set-attr "$CROSS" transform "translate(32 0) rotate($((45 + $1))) scale(.606)"
        ;;
    wide) need "${1:-}"; edit set-attr "$CROSS" stroke-width "$1" ;;
    add) edit insert / 3 '<circle cx="132" cy="-30" r="7" fill="#ffd400"/>' ;;
    drop) drop_extras ;;
    tui)
        say xtxp-tui "$DOC" --server "$SERVER"
        exec target/release/xtxp-tui "$DOC" --server "$SERVER"
        ;;
    orbit)
        say xtxp-orbit "$DOC" --server "$SERVER"
        exec target/release/xtxp-orbit "$DOC" --server "$SERVER"
        ;;
    reset)
        # Every attribute of every element back to the seed's, and the ones the
        # steps, xtxp-orbit or the phone add (transforms from drags, styles,
        # colours) removed, so it also undoes edits made outside this script.
        ops=()
        add_op() { [ ${#ops[@]} -gt 0 ] && ops+=(","); ops+=("$@"); }
        clear_attrs() { local p=$1 a; shift; for a in "$@"; do add_op remove-attr "$p" "$a"; done; }
        add_op set-attr "$BG" x -48
        add_op set-attr "$BG" y -48
        add_op set-attr "$BG" width 204
        add_op set-attr "$BG" height 110
        add_op set-attr "$BG" fill "#3347ff"
        clear_attrs "$BG" transform style stroke opacity
        add_op set-attr 2 fill none
        add_op set-attr 2 stroke-width 6
        clear_attrs 2 transform style stroke opacity
        add_op set-attr "$CROSS" transform "$CROSS_TRANSFORM"
        add_op set-attr "$CROSS" stroke-width 9.9
        clear_attrs "$CROSS" style fill stroke opacity
        add_op set-attr "$RIGHT" transform "translate(64 0)"
        add_op set-attr 2/3 transform "translate(92 0)"
        clear_attrs "$LEFT" transform style fill stroke stroke-width opacity
        clear_attrs "$RIGHT" style fill stroke stroke-width opacity
        clear_attrs 2/3 style fill stroke stroke-width opacity
        for p in 2/1/0 2/1/1 2/1/2 2/2/0 2/2/1 2/2/2; do
            clear_attrs "$p" transform style fill stroke stroke-width opacity
        done
        printf '\033[2m$ xtxp-muppet edit %s set-attr ... (%d ops: every attribute back to the seed'"'"'s)\033[0m\n' "$DOC" "$(( $(printf '%s\n' "${ops[@]}" | grep -cx ,) + 1 ))"
        "$MUPPET" --server "$SERVER" edit "$DOC" "${ops[@]}" >/dev/null
        drop_extras >/dev/null
        ;;
    *)
        sed -n '2,33p' "$0" | sed 's/^# \{0,1\}//'
        [ -z "$STEP" ] && exit 0 || exit 2
        ;;
esac
