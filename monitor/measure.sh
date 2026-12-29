#!/bin/sh
set -eu
pid=$(pgrep -x Monitor) || { echo "Monitor is not running"; exit 1; }
echo "Measuring for 30 seconds, keep the menu closed"
top -l 11 -s 3 -pid "$pid" -stats cpu,mem | awk '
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
        printf "CPU average %.2f%%, memory %.1f MB -> %.1f MB\n", average, first, last
        if (average > 1.5) print "WARNING: CPU above 1.5%"
        if (last - first > 2) print "WARNING: memory grew"
    }'
