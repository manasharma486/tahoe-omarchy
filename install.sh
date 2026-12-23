#!/usr/bin/env bash
# A bare invocation always requires an interactive review.
set -euo pipefail

root=$(dirname -- "$(readlink -f -- "$0")")
python=/usr/bin/python3
if [[ ! -x "$python" ]]; then
    printf '%s\n' 'Tahoe requires Python 3.11 or newer. Install the python package first.' >&2
    exit 1
fi
"$python" -I -B -c 'import sys
if sys.version_info < (3, 11):
    raise SystemExit("Tahoe requires Python 3.11 or newer.")'

case "${1-}" in
    ""|--interactive|--tui|--plain)
        if [[ ! -t 0 || ! -t 1 ]]; then
            printf '%s\n' 'Open a terminal for interactive setup. Use --check or --dry-run to preview from a script.' >&2
            exit 2
        fi
        if [[ $# -gt 0 && $1 != --plain ]]; then shift; fi
        exec "$python" -I -B "$root/tui.py" "$@"
        ;;
    -h|--help)
        printf '%s\n' 'Run ./install.sh in a terminal for guided setup and recovery.' \
            '  --tui, --interactive   Start interactive setup' \
            '  --plain                Use numbered prompts' \
            '  --apply                Install with defaults without the wizard' ''
        ;;
    --apply)
        shift
        ;;
esac
exec "$python" -I -B "$root/snapshot.py" install "$@"
