#!/bin/bash

pause_with_error() {
    printf '\n%s\n' "$1" >&2
    if [[ -t 0 ]]; then
        read -r -p 'Trykk Retur for å lukke. ' response
    fi
}

if [[ "$(/usr/bin/uname -s)" != Darwin || "$(/usr/bin/uname -m)" != arm64 ]]; then
    pause_with_error 'Krever en Mac med Apple Silicon. Kjør Terminal uten Rosetta.'
    exit 1
fi

macos_version="$(/usr/bin/sw_vers -productVersion)"
if [[ "${macos_version%%.*}" -lt 12 ]]; then
    pause_with_error 'Krever macOS 12 eller nyere.'
    exit 1
fi

app_dir="$(cd -- "$(/usr/bin/dirname -- "$0")" && pwd -P)" || exit 1
bin_dir="$app_dir/Komponenter/bin"
for executable in spotdl ffmpeg ffprobe deno; do
    if [[ ! -x "$bin_dir/$executable" ]]; then
        pause_with_error "Finner ikke $executable. Pakk ut hele ZIP-filen på nytt."
        exit 1
    fi
done

export PATH="$bin_dir:$PATH"
if ! "$bin_dir/ffmpeg" -version >/dev/null || ! "$bin_dir/deno" --version >/dev/null; then
    pause_with_error 'Kunne ikke starte medfølgende FFmpeg eller Deno. Se meldingen ovenfor.'
    exit 1
fi

printf '%s\n' 'Starter spotDL på http://127.0.0.1:8800/' \
    'La dette Terminal-vinduet stå åpent mens du bruker appen. Trykk Ctrl+C for å stoppe.'
"$bin_dir/spotdl" web --host 127.0.0.1 --port 8800 --keep-alive --ffmpeg "$bin_dir/ffmpeg"
status=$?
if [[ "$status" -ne 0 && "$status" -ne 130 ]]; then
    pause_with_error "spotDL avsluttet med kode $status. Se meldingen ovenfor."
fi
exit "$status"
