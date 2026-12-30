#!/bin/sh
set -eu
pid=$(pgrep -u "$(id -u)" -x Monitor) || { echo "Monitor is not running"; exit 1; }
log="$HOME/Library/Logs/persutils/monitor.csv"
mkdir -p "$(dirname "$log")"
touch "$log"
version=$(git -C "$(dirname "$0")" describe --always --dirty)
now=$(date '+%Y-%m-%d %H:%M')
echo "Measuring for 30 seconds, keep the menu closed"
top -l 11 -s 3 -pid "$pid" -stats cpu,mem | awk -v log_file="$log" -v version="$version" -v now="$now" '
    function show(label, row,    field) {
        split(row, field, ",")
        printf "%-6s%.2f%% CPU, %.1f MB\n", label, field[3], field[4]
    }
    /^%CPU/ {
        getline
        if (++samples == 1) next
        cpu += $1
        last = $2 + 0
        if ($2 ~ /K/) last /= 1024
        if ($2 ~ /G/) last *= 1024
        if (samples == 2) first = last
    }
    END {
        if (samples < 2) { print "No samples"; exit 1 }
        average = cpu / (samples - 1)
        while ((getline row < log_file) > 0) {
            if (oldest == "") oldest = row
            previous = row
        }
        close(log_file)
        current = sprintf("%s,%s,%.2f,%.1f", now, version, average, last)
        print current >> log_file
        show("now", current)
        if (previous != "") {
            show("last", previous)
            show("first", oldest)
        }
        if (average > 1.5) print "WARNING: CPU above 1.5%"
        if (last - first > 2) print "WARNING: memory grew"
    }'
