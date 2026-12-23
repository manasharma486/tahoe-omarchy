#!/bin/bash
set -euo pipefail
exec /usr/bin/python3 -B "$(dirname "$(readlink -f "$0")")/snapshot.py" capture "$@"
