#!/bin/sh
# board/tree.sh DIR [FOLDER] -- the tree a board builds its own kernel from (docs/build.md, 3h), made in DIR from the last ./build.sh:
# each file the build read under the name build/kernel.files gives it, BUILD/ for what the build writes, and BUILD.ARG, the
# words of `build @BUILD.ARG` (the options, then the files). On another machine, in DIR,
#     cancho build $(cat BUILD.ARG)
# writes the same image as the board's `build @BUILD.ARG` and as ./build.sh (the names change no byte: section 1).
# With FOLDER the tree is under it, and so is every name: `build @FOLDER/BUILD.ARG`, from the directory FOLDER is in
# (docs/film-a.md: a card whose top has other folders of these names, and an agent lent this one).
set -eu
[ $# = 1 ] || [ $# = 2 ] || { echo "usage: board/tree.sh DIR [FOLDER]" >&2; exit 2; }
[ -f build/kernel.files ] && [ -f build/kernel.args ] || { echo "board/tree.sh: run ./build.sh first" >&2; exit 1; }
out=$1${2:+/$2}
under=${2:+$2/}
mkdir -p "$out/BUILD"
files=
while IFS="$(printf '\t')" read -r from name; do
    mkdir -p "$out/$(dirname "$name")"
    cp "$from" "$out/$name"
    # the layout names its boot page as this tree has it (a card's names are upper case; a system whose names tell case apart reads the tree too)
    case $name in *.LAYOUT) sed 's/^boot boot\.S$/boot BOOT.S/' "$from" > "$out/$name" ;; esac
    case $name in *.CHO) files="$files $under$name" ;; esac
done < build/kernel.files
printf '%s%s\n' "$(sed -e "s, BOARD/PI.LAYOUT, ${under}BOARD/PI.LAYOUT," -e "s, BUILD/KERNEL8.IMG, ${under}BUILD/KERNEL8.IMG," build/kernel.args)" "$files" > "$out/BUILD.ARG"
echo "board/tree.sh: $(echo $files | wc -w | tr -d ' ') files, $(du -sk "$out" | cut -f1) KB, BUILD.ARG $(wc -c < "$out/BUILD.ARG" | tr -d ' ') bytes"
