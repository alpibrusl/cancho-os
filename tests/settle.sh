#!/bin/sh
# When does test.sh stop the kernel? Once every line typed was read and answered, and not at a prompt between two of them,
# though the machine stands still there. And at once when there is nothing left to wait for. No QEMU: tests/settle's stand-in.
#   tests/settle.sh        from the top of the repository, build/ made
PATH="$PWD/tests/settle:$PATH"; export PATH
bad=0
say() { if [ "$1" = 0 ]; then echo "ok    $2"; else echo "FAILS $2"; bad=1; fi; }
SETTLE=30 ./test.sh one slow two three > build/settle.txt 2>&1
grep -q '^answered three' build/settle.txt; say $? "lines typed ahead are all answered, the machine standing still at the prompt before them"
SETTLE=30 ./test.sh slow again again > build/settle.txt 2>&1
[ "$(grep -c '^answered again' build/settle.txt)" = 2 ]; say $? "the same line twice: both are answered"
SETTLE=30 ./test.sh slow names names > build/settle.txt 2>&1
[ "$(grep -c '^answered names' build/settle.txt)" = 2 ]; say $? "an answer with the line's own words in it is not taken for the line typed again"
SETTLE=30 ./test.sh slow '#wait 30' after > build/settle.txt 2>&1
grep -q '^answered after' build/settle.txt; say $? "a line after \`#wait\` is answered"
SETTLE=30 ./test.sh slow two '#wait 30' three > build/settle.txt 2>&1
[ "$(grep -n '^answered two' build/settle.txt | cut -d: -f1)" -lt "$(grep -n '^> three' build/settle.txt | cut -d: -f1)" ]; say $? "\`#wait\` waits for the line typed before it"
t=$(date +%s); SETTLE=30 ./test.sh one two > build/settle.txt 2>&1; t=$(($(date +%s) - t))
[ "$t" -le 8 ]; say $? "nothing left to wait for: it ends at once"
exit $bad
