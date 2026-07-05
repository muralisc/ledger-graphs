#!/bin/bash

# https://www.sundialdreams.com/report-scripts-for-ledger-cli-with-gnuplot/

export LEDGER_FILE=$1
export LEDGER_PRICE_DB=$2
export FOLDER="$3"

shift #unset $3 if any
shift #unset $2 if any
shift #unset $1 if any

ledger_run_date=${LEDGER_TEST_DATE:-$(date +%Y-%m-%d)}
mkdir -p "$FOLDER"
echo "$ledger_run_date" > "$FOLDER/ledger_run_date.txt"

if [[ -z "$LEDGER_TERM" ]]; then
  LEDGER_TERM="qt size 1280,720 persist"
fi

pushd $FOLDER

cat /dev/null > graph2_monthly_income-parallel.txt
cat /dev/null > graph2_monthly_expense-parallel.txt
cat /dev/null > graph2_monthly_income.txt
cat /dev/null > graph2_monthly_expense.txt
CURRENT_MONTH_START=$(date -d "$ledger_run_date" +"%Y-%m-01")
TIME_DIFF=14mo
START_TIME=$(dateadd "$CURRENT_MONTH_START" -$TIME_DIFF --format="%Y-%m-%d")
for cdate in $(dateseq $START_TIME 1mo $CURRENT_MONTH_START); do
  ledger \
      -f $LEDGER_FILE \
      --begin $cdate --end $(dateadd $cdate 1mo) \
      -X GBP \
      -jMn reg \
      --plot-amount-format="%(format_date(date, \"%Y-%m-%d\")) %(abs(quantity(scrub(floor(display_amount)))))\n" \
      '^Income' "$@" >> graph2_monthly_income-parallel.txt &
  ledger -f $LEDGER_FILE \
      --begin $cdate --end $(dateadd $cdate 1mo) \
      -X GBP \
      -jMn reg \
      --plot-amount-format="%(format_date(date, \"%Y-%m-%d\")) %(abs(quantity(scrub(floor(display_amount)))))\n" \
      '^Expe' "$@" >> graph2_monthly_expense-parallel.txt &
done
wait
sort graph2_monthly_income-parallel.txt > graph2_monthly_income.txt
sort graph2_monthly_expense-parallel.txt > graph2_monthly_expense.txt


(cat <<EOF) | python3 | sort > graph2_monthly_savings.txt
#!/usr/local/bin/python3
import csv
from collections import defaultdict


date_val = defaultdict(int)
with open('graph2_monthly_income.txt') as income:
    inc = csv.reader(income, delimiter=' ')
    for row in inc:
        date_val[row[0]] = int(row[1])
with open('graph2_monthly_expense.txt') as expense:
    inc = csv.reader(expense, delimiter=' ')
    for row in inc:
        date_val[row[0]] = date_val[row[0]] - int(row[1])

for k in date_val:
    print(k, date_val[k])
EOF

echo "Creating file $FOLDER/graph2_monthly_inc_exp.png"
(cat <<EOF) | gnuplot
  # set terminal $LEDGER_TERM
  set terminal pngcairo size 1750,900 enhanced font "Verdana,10"
  # set terminal canvas mousing size 1750, 900
  set output "$FOLDER/graph2_monthly_inc_exp.png"
  set xdata time
  set timefmt "%Y-%m-%d"
  set format x "%d/%m/%Y-%b"
  set format y "%'.0f"
  set xtics nomirror scale 0 rotate by -55
  set style line 1 lc rgb '#0060ad' lt 1 lw 2 pt 7 pi -1 ps 1.5
  set style line 12 lc rgb '#88ffccff' lt 1 lw 1.5
  set title "Monthly Income and Expenses $ledger_run_date"
  set ylabel "Income, Expense"
  set logscale y 2

  set y2label "(Income) - (Expense)"
  set y2tics textcolor rgb "red"
  set grid xtics ytics ls 12

  set rmargin 10
  set decimal locale

  plot \
    "graph2_monthly_income.txt" using 1:2 with linespoints title "Income" ls 1 linecolor rgb "#ad8c11", \
                     '' using 1:2:2 with labels left font "Courier,12" rotate by 15 offset 1,1 textcolor "#3d3ded" notitle, \
    "graph2_monthly_expense.txt" using 1:2 with linespoints title "Expense" ls 1 linecolor rgb "red", \
                     '' using 1:2:2 with labels left font "Courier,12" rotate by 45 offset 1,1 textcolor "red" notitle, \
    "graph2_monthly_savings.txt" using 1:2 with linespoints title "Income - Expense" ls 1 linecolor rgb "#dd0060ad" axes x1y2, \
                     '' using 1:2:2 with labels left font "Courier,12" rotate by 45 offset 1,1 textcolor linestyle 1 notitle axes x1y2
EOF
popd
