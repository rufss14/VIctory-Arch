#!/usr/bin/env bash
# Clean-room check (docs/clean-room.md): fails if a tracked file names a
# commercial title, its publisher or its file formats, or carries offsets
# into a title's executable. Run locally before a pull request; CI runs it
# on every push and pull request.
#   scripts/clean-room-check.sh
set -euo pipefail
cd "$(git rev-parse --show-toplevel)"

# The name list is stored rot13-encoded, so this file is not itself a match
# (or a search hit). Decode: tr 'A-Za-z' 'N-ZA-Mn-za-m'.
names=(
    'tenaq gursg nhgb'
    '\otgn ?(i|iv|vi|5|6)\o'
    '\otgn6\o'
    'ebpxfgne'
    'gnxr-?gjb\o|gnxr gjb vagrenpgvir'
    'erq qrnq'
    '\oeqe ?[23]?\o'
    '\.ecs\o'
    'fpneyrgg_znfgre'
    '\oentr ratvar\o'
    'fbpvny ?pyho'
    '\oftq5\o'
)
# Offsets into a title's image, as comments wrote them before the cleanup.
offsets='(title|image) ?\+ ?0x[0-9a-f]{4,}'

skip=(':!scripts/clean-room-check.sh' ':!.gitignore' ':!Cargo.lock')
fail=0
for n in "${names[@]}"; do
    p=$(printf '%s' "$n" | tr 'A-Za-z' 'N-ZA-Mn-za-m')
    if git grep -n -I -i -E "$p" -- . "${skip[@]}"; then fail=1; fi
done
if git grep -n -I -i -E "$offsets" -- . "${skip[@]}"; then fail=1; fi

if [[ $fail == 1 ]]; then
    echo >&2
    echo "clean-room check: the lines above name a commercial title or point into its code." >&2
    echo "Say \"the title\" instead, and keep title-specific code out of the tree (docs/clean-room.md)." >&2
    exit 1
fi
echo "clean-room check: ok"
