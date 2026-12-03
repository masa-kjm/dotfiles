#!/bin/sh

if [ "$#" -ne 1 ] || [ -z "$1" ]; then
  printf '%s\n' 'Expected one Homebrew formula name.' >&2
  exit 3
fi

if ! command -v brew >/dev/null 2>&1; then
  printf '%s\n' 'Homebrew must be available on PATH.' >&2
  exit 3
fi

installed=$(brew list --formula -1) || exit 3
printf '%s\n' "$installed" | grep -Fxq -- "$1"
case $? in
  0) exit 0 ;;
  1) exit 1 ;;
  *) exit 3 ;;
esac
