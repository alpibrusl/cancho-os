#!/bin/bash
# own-cut.sh -- a power cut at every sector `pages` writes (docs/own-files.md, "A power cut, at each moment").
#
#   ./own-cut.sh OWNERKEY AGENTKEY VOLUME
#
# VOLUME is a FAT volume another system made, with BIG.BIN on it. tests/own.py makes a base from it (the directories and
# KEYS.TXT), then cuts the power after 1, 2, 3, ... sectors of `pages DB`, each on a fresh copy, until `pages` ends whole.
# Each copy is judged by the system's own checker (`fsck.fat -n` on Linux, `fsck_msdos -n` on macOS) and reader (`mcopy`
# on Linux, a mount on macOS): the checker may say only what the table in docs/own-files.md allows, all of it about the one
# own file being changed or about clusters no file names; BIG.BIN, KEYS.TXT and HOSTKEY.BIN are as they were, byte for byte;
# every line of LOG.TXT follows from the one before (tests/checklog.py); and DB/P is at a length the program's history has,
# each sector of it as one state of that history has it (tests/own_states.py). Exits 1 at the first copy that is not so.
set -u
cd "$(dirname "$0")"
owner=$1; agent=$2; volume=$3
work=build/own-cut
rm -rf "$work"; mkdir -p "$work"
base="$work/base.img"
python3 tests/own.py cut "$owner" "$agent" "$volume" "$base" 1 100000 > "$work/cuts.txt" || { cat "$work/cuts.txt"; exit 1; }

# The files of a copy that are not the program's own, into a directory, by the system's own reader.
files_of() {
    local img=$1 out=$2
    mkdir -p "$out"
    if command -v mcopy > /dev/null; then
        for f in BIG.BIN KEYS.TXT HOSTKEY.BIN LOG.TXT; do mcopy -n -i "$img" "::$f" "$out/$f" 2> /dev/null; done
        mcopy -n -i "$img" "::DB/P" "$out/P" 2> /dev/null
    else
        local d; d=$(hdiutil attach -imagekey diskimage-class=CRawDiskImage -nomount "$img" | awk 'NR==1{print $1}')
        mkdir -p "$work/mnt"
        mount -t msdos -o rdonly "$d" "$work/mnt" && for f in BIG.BIN KEYS.TXT HOSTKEY.BIN LOG.TXT; do cp "$work/mnt/$f" "$out/$f" 2> /dev/null; done; cp "$work/mnt/DB/P" "$out/P" 2> /dev/null
        umount "$work/mnt" 2> /dev/null; hdiutil detach "$d" > /dev/null
    fi
}

# What the checker says that is not allowed: nothing about a file outside DB, no cluster in two files.
check() {
    local img=$1
    if command -v fsck.fat > /dev/null; then
        fsck.fat -n "$img" 2>&1
    else
        fsck_msdos -n "$img" 2>&1
    fi
}

files_of "$base" "$work/base"
whole=$(grep -o '"whole_after": [0-9]*' "$work/cuts.txt" | grep -o '[0-9]*$')
[ -n "$whole" ] || { echo "own-cut: pages never ended whole"; cat "$work/cuts.txt"; exit 1; }
clean=0; found=0
for n in $(seq 1 "$whole"); do
    img="$work/base.img.cut$n"
    said=$(check "$img")
    status=$?
    # what a checker says of a volume, less what it says of every volume (its phases, its count of files)
    findings=$(echo "$said" | grep -v -E '^\*\* |^fsck\.fat [0-9]|^Warning: [0-9]+ files, |^[^ ]+: [0-9]+ files, |^Leaving filesystem unchanged|^\s*$')
    # and less what docs/own-files.md allows: a chain longer than the length of a file under DB, or of LOG.TXT while the
    # record's line is added; clusters no file names; the two copies of the table not the same; FAT32's count of free
    # clusters, a hint, not right; each in the words of each checker
    bad=$(echo "$findings" | grep -v -E '^Warning: /(DB/[^ ]+|LOG\.TXT) has too many clusters allocated|^Warning: Free space in FSInfo block \([0-9]+\) not correct \([0-9]+\)|^Drop superfluous clusters\? no|^Fix\? no|^Warning: Found [0-9]+ orphaned clusters|^Warning: Found orphan cluster\(s\)|^/(DB/[^ ]+|LOG\.TXT)$|^  File size is [0-9]+ bytes, cluster chain length is (> )?[0-9]+ bytes\.|^  Truncating file to [0-9]+ bytes\.|^Reclaimed [0-9]+ unused clusters? \([0-9]+ bytes\)( in [0-9]+ chains?)?\.|^Free cluster summary wrong \([0-9]+ vs\. really [0-9]+\)|^  Auto-correcting\.|^FATs differ but appear to be intact\.|^  Using first FAT\.')
    if [ "$status" = 0 ]; then clean=$((clean + 1)); else found=$((found + 1)); fi
    if [ -n "$bad" ]; then
        echo "own-cut: after $n sectors the checker says what no cut of an own file may leave:"; echo "$said"; exit 1
    fi
    files_of "$img" "$work/c$n"
    for f in BIG.BIN KEYS.TXT HOSTKEY.BIN; do
        [ -f "$work/base/$f" ] || continue
        cmp -s "$work/base/$f" "$work/c$n/$f" || { echo "own-cut: after $n sectors $f is not what it was"; exit 1; }
    done
    python3 tests/checklog.py "$work/c$n/LOG.TXT" > /dev/null || { echo "own-cut: after $n sectors the record does not follow"; exit 1; }
    python3 tests/own_states.py "$work/c$n/P" > "$work/p.txt" || { echo "own-cut: after $n sectors $(cat "$work/p.txt")"; exit 1; }
    [ -n "$findings" ] && echo "after $n sectors: $(echo "$findings" | tr '\n' ' ' | cut -c1-200)" >> "$work/findings.txt"
    rm -rf "$work/c$n"
done
echo "own-cut: $whole cuts, one after each sector pages writes: $clean found nothing wrong, $found found only what the table allows; BIG.BIN, KEYS.TXT and HOSTKEY.BIN as they were, the record following and DB/P a state of its history after every one"
