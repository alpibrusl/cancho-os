#!/bin/sh
# The README and the site (docs/index.html) name one version: the kernel's own, from its banner in src/kernel.cho.
# A pull request that raises the version fails here until both say the new one, so the page is read again with
# every version; one that leaves an older version in either fails too. Run by CI (.github/workflows/site.yml).
set -eu
cd "$(dirname "$0")/.."
v=$(sed -n 's/.*"cancho-os \(0\.0\.[0-9][0-9]*\): a kernel.*/\1/p' src/kernel.cho)
if [ -z "$v" ]; then echo "src/kernel.cho: no 'cancho-os 0.0.N: a kernel' banner"; exit 1; fi
bad=0
for f in README.md docs/index.html; do
    # a version is 0.0.N not inside a longer number (an address such as 10.0.0.1 is not one)
    found=$(grep -oE '(^|[^0-9.])0\.0\.[0-9]+' "$f" | sed 's/^[^0]*//' | sort -u)
    for w in $found; do
        if [ "$w" != "$v" ]; then echo "$f names $w; only $v, the kernel's version, belongs there"; bad=1; fi
    done
    case " $(echo $found) " in
        *" $v "*) ;;
        *) echo "$f does not name $v, the kernel's version"; bad=1 ;;
    esac
done
[ $bad = 0 ] && echo "README.md and docs/index.html name $v, the kernel's version, and no other"
exit $bad
