#!/usr/bin/env bash
# Daily Kōon storage health check: Btrfs error counters, NVMe SMART counters,
# and current-boot NVMe/Btrfs/IO_PAGE_FAULT error lines. Exits non-zero on new
# errors so the systemd unit is visible in `systemctl --failed`.
set -uo pipefail

STATE_DIR=/var/lib/koon-storage-health
STATE_FILE="$STATE_DIR/nvme_err_entries"
mkdir -p "$STATE_DIR"

status=0
say() { printf '%s koon-storage-health: %s\n' "$(date -Is)" "$*"; }

if [[ ${EUID:-$(id -u)} -ne 0 ]]; then
    say "ERROR must run as root (NVMe SMART log access)"
    exit 1
fi

# 1. Btrfs device error counters.
btrfs_stats="$(btrfs device stats / 2>/dev/null || true)"
btrfs_bad="$(printf '%s\n' "$btrfs_stats" | awk -F'[.[:space:]]+' '/_errs/ && $0 !~ / 0$/' || true)"
if [[ -n "$btrfs_bad" ]]; then
    say "ERROR Btrfs device stats: $(printf '%s' "$btrfs_bad" | tr '\n' ';')"
    status=1
else
    say "OK Btrfs device stats clean"
fi

# 2. NVMe SMART counters.
if command -v nvme >/dev/null 2>&1 && [[ -e /dev/nvme0 ]]; then
    smart="$(nvme smart-log /dev/nvme0 2>/dev/null || true)"
    if [[ -z "$smart" ]]; then
        say "ERROR unable to read NVMe SMART log"
        status=1
    else
        getval() {
            printf '%s\n' "$smart" | awk -F: -v key="$1" '
                $1 ~ ("^[[:space:]]*" key "[[:space:]]*$") {
                    gsub(/[[:space:]]/, "", $2); print $2; exit
                }'
        }
        critical="$(getval critical_warning)"
        media="$(getval media_errors)"
        entries="$(getval num_err_log_entries)"
        temp="$(getval temperature)"
        pct="$(getval percentage_used)"
        say "NVMe SMART critical_warning=${critical:-?} media_errors=${media:-?} num_err_log_entries=${entries:-?} percentage_used=${pct:-?} temperature=${temp:-?}"

        if [[ -n "${critical:-}" && "$critical" != 0 ]]; then
            say "ERROR NVMe critical_warning=$critical"
            status=1
        fi
        if [[ -n "${media:-}" && "$media" != 0 ]]; then
            say "ERROR NVMe media_errors=$media"
            status=1
        fi
        if [[ "$entries" =~ ^[0-9]+$ ]]; then
            prev="$(cat "$STATE_FILE" 2>/dev/null || true)"
            if [[ ! "$prev" =~ ^[0-9]+$ ]]; then
                printf '%s\n' "$entries" >"$STATE_FILE"
                say "BASELINE NVMe num_err_log_entries=$entries"
            elif (( entries > prev )); then
                say "ERROR NVMe num_err_log_entries increased $prev -> $entries"
                printf '%s\n' "$entries" >"$STATE_FILE"
                status=1
            else
                say "OK NVMe num_err_log_entries=$entries (baseline $prev)"
            fi
        else
            say "WARN unable to parse NVMe num_err_log_entries='${entries:-}'"
        fi
    fi
else
    say "WARN NVMe device /dev/nvme0 or nvme tool unavailable"
fi

# 3. Current-boot kernel NVMe/Btrfs/IOMMU fault lines.
boot_errors="$(journalctl -b -k --no-pager 2>/dev/null \
    | grep -E 'nvme.*(timeout|reset|error|abort)|I/O error, dev nvme|BTRFS error|IO_PAGE_FAULT' || true)"
if [[ -n "$boot_errors" ]]; then
    say "ERROR current boot has NVMe/Btrfs/IO_PAGE_FAULT error lines: $(printf '%s\n' "$boot_errors" | wc -l)"
    printf '%s\n' "$boot_errors" | tail -10
    status=1
else
    say "OK current boot has no NVMe/Btrfs/IO_PAGE_FAULT error lines"
fi

# 4. Last scrub summary (for operator visibility).
scrub="$(btrfs scrub status -d / 2>/dev/null | grep -E 'Status:|Duration:|Error summary:' | tr '\n' ' ' || true)"
[[ -n "$scrub" ]] && say "Last scrub: $scrub"

exit "$status"
