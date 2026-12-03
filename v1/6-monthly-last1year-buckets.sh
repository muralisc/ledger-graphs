#!/bin/bash
# Value of each bucket (Buckets:<name>, depth 2) in GBP at the start of each
# month over the last year, plus today.
#
# Expects a journal where every asset is assigned to a top-level
# `Buckets:<name>` account (e.g. via automated "mirror" transactions).
# Bucket names are discovered from the journal; sub-buckets roll up into
# their parent. Buckets with no postings are not plotted.
#
# Usage: 6-monthly-last1year-buckets.sh LEDGER_FILE LEDGER_PRICE_DB FOLDER

export LEDGER_FILE=$(realpath "$1")
export LEDGER_PRICE_DB=${2:+$(realpath "$2")}
export FOLDER="$3"

shift #unset $3 if any
shift #unset $2 if any
shift #unset $1 if any

ledger_run_date=${LEDGER_TEST_DATE:-$(date +%Y-%m-%d)}
mkdir -p "$FOLDER"
echo "$ledger_run_date" > "$FOLDER/ledger_run_date.txt"

# Pass the price db explicitly: a --price-db in ~/.ledgerrc would otherwise
# override the LEDGER_PRICE_DB environment variable.
PRICE_DB_OPT=()
[[ -n "$LEDGER_PRICE_DB" ]] && PRICE_DB_OPT=(--price-db "$LEDGER_PRICE_DB")

pushd "$FOLDER" || exit 1

CURRENT_MONTH_START=$(date -d "$ledger_run_date" +"%Y-%m-01")
START_TIME=$(dateadd "$CURRENT_MONTH_START" -1y --format="%Y-%m-%d")

mapfile -t buckets < <(ledger -f "$LEDGER_FILE" accounts '^Buckets:' | cut -d: -f1-2 | sort -u)
if [[ ${#buckets[@]} -eq 0 ]]; then
    echo "No Buckets:* accounts found in $LEDGER_FILE" >&2
    exit 1
fi

# One "date<TAB>account<TAB>value" line per bucket per month.
# Commodities with no GBP price as of a month stay unconverted; they are
# left out of that month's value and reported on stderr.
cat /dev/null > graph6_buckets-parallel.tmp
cat /dev/null > graph6_unpriced-parallel.tmp
# Sample points: the 1st of each month (value at the start of that day), plus
# the run date itself when it isn't a month start, so the latest point uses the
# newest prices. Each entry is "label end" where --end is exclusive.
points=()
for cdate in $(dateseq "$START_TIME" 1mo "$CURRENT_MONTH_START"); do points+=("$cdate $cdate"); done
if [[ "$ledger_run_date" != "$CURRENT_MONTH_START" ]]; then
    points+=("$ledger_run_date $(date -d "$ledger_run_date +1 day" +%Y-%m-%d)")
fi
for point in "${points[@]}"; do
    read -r cdate end_date <<< "$point"
    ledger -f "$LEDGER_FILE" "${PRICE_DB_OPT[@]}" \
        bal '^Buckets:' \
        -X GBP \
        --end "$end_date" \
        --depth 2 \
        --flat \
        --no-total \
        --balance-format="%(account)\t%(scrub(display_total))\n" \
        "$@" | awk -F'\t' -v d="$cdate" -v unpriced=graph6_unpriced-parallel.tmp '
            function flush() { if (acct != "") printf "%s\t%s\t%d\n", d, acct, int(sum) }
            NF == 2 { flush(); acct = $1; sum = 0; amt = $2 }
            NF == 1 { amt = $1 }
            {
                gsub(/^ +| +$/, "", amt)
                n = split(amt, f, " ")
                if (f[n] == "GBP") { q = f[1]; gsub(/,/, "", q); sum += q }
                else if (n >= 2)   { print d " " acct " " f[n] >> unpriced }
            }
            END { flush() }' >> graph6_buckets-parallel.tmp &
done
wait
if [[ -s graph6_unpriced-parallel.tmp ]]; then
    echo "Warning: no GBP price, excluded from bucket values:" >&2
    awk '{print "  " $2 ": " $3}' graph6_unpriced-parallel.tmp | sort | uniq -c >&2
fi
rm graph6_unpriced-parallel.tmp

# Pivot to a table: date, then one column per bucket (0 where a bucket is empty)
header="date"
for b in "${buckets[@]}"; do header+="\t${b#Buckets:}"; done
{
    echo -e "$header"
    sort graph6_buckets-parallel.tmp | awk -F'\t' -v cols="${buckets[*]}" '
        BEGIN { n = split(cols, col, " ") }
        { v[$1, $2] = $3; if (!($1 in seen)) { seen[$1] = 1; ds[++m] = $1 } }
        END {
            for (i = 1; i <= m; i++) {
                line = ds[i]
                for (j = 1; j <= n; j++) line = line "\t" ((ds[i], col[j]) in v ? v[ds[i], col[j]] : 0)
                print line
            }
        }'
} > graph6_buckets.tmp
rm graph6_buckets-parallel.tmp

# Legend titles carry the latest value, e.g. "Emergency (24,873)"
# Each bucket gets its own point shape and dash pattern as well as colour,
# so lines stay distinguishable without relying on colour (colour-blind safe).
last_row=$(tail -1 graph6_buckets.tmp)
point_types=(7 5 9 11 13 15 6 4 8 10 12 14 1 2 3)   # filled shapes first, then open, then + x *
dash_types=(1 2 4 5 3)
plot_cmd=""
# Plot (and so list in the legend) in descending order of latest value.
# Colours/shapes/dashes stay keyed to the bucket's alphabetical index, so a bucket
# keeps the same look when the order changes.
mapfile -t order < <(for i in "${!buckets[@]}"; do
    echo -e "$i\t$(echo "$last_row" | cut -f$((i + 2)))"
done | sort -t$'\t' -k2,2nr -k1,1n | cut -f1)
for i in "${order[@]}"; do
    col=$((i + 2))
    name=${buckets[$i]#Buckets:}
    latest=$(echo "$last_row" | cut -f"$col" | sed ':a;s/\B[0-9]\{3\}\b/,&/;ta')
    # The first series carries the x tick labels: one per month start (the
    # extra "today" point gets no label, so it can't collide with the 1st).
    xtic=""
    [[ -z "$plot_cmd" ]] && xtic=':xtic(substr(strcol(1),9,10) eq "01" ? strftime("%d/%m/%Y-%b", timecolumn(1)) : "")'
    plot_cmd+="\"graph6_buckets.tmp\" using 1:$col$xtic with linespoints lt $((i + 1)) lw 2 ps 1.8 pt ${point_types[i % ${#point_types[@]}]} dt ${dash_types[i % ${#dash_types[@]}]} title \"$name ($latest)\", "
done
plot_cmd=${plot_cmd%, }

echo "Creating file $FOLDER/graph6_buckets.png"
(cat <<EOF) | gnuplot
  set terminal pngcairo size 1750,900 enhanced font 'Verdana,10'
  set output "$FOLDER/graph6_buckets.png"
  set datafile separator "\t"
  set key autotitle columnhead outside right top
  set xdata time
  set timefmt "%Y-%m-%d"
  set format x "%d/%m/%Y-%b"
  set xtics nomirror scale 0 rotate by -55
  set logscale y
  set format y "%.0s %c"
  set grid back ls 12
  set title "Buckets (GBP, log scale) as on ${ledger_run_date}"
  set ylabel "Amount (GBP)"
  plot $plot_cmd
EOF
popd || exit 1
