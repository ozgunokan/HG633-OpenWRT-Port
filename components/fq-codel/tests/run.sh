#!/bin/sh
# Userspace davranis testi: gercek sch_fq_codel.c + codel.h, mock cekirdek API'leri ile.
set -e
D=$(cd "$(dirname "$0")" && pwd)
B=$(mktemp -d)
mkdir -p "$B/stubs/linux" "$B/stubs/net" "$B/stubs/asm"
for h in $(grep -h '^#include <' "$D/../src/net/sched/sch_fq_codel.c" "$D/../src/include/net/codel.h" | sed 's/#include <\(.*\)>/\1/'); do
	touch "$B/stubs/$h"
done
echo '#include <asm/errno.h>' > "$B/stubs/linux/errno.h"
cp "$D/../src/include/net/codel.h" "$B/stubs/net/codel.h"
${CC:-gcc} -std=gnu11 -O1 -g -Wall -Wno-unused-function -fsanitize=address,undefined \
	-I "$B/stubs" -iquote "$D/../src/net/sched" -iquote "$D" -o "$B/t" "$D/test.c"
"$B/t"
rm -rf "$B"
