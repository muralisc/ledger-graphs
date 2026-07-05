#!/bin/bash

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
cat /dev/null > graph5_yearly_income.tmp
cat /dev/null > graph5_yearly_expense.tmp

CURRENT_MONTH_START=$(date -d "$ledger_run_date" +"%Y-%m-01")
TIME_DIFF=1y
START_TIME=$(dateadd "$CURRENT_MONTH_START" -1y --format="%Y-%m-%d")

for cdate in $(dateseq $START_TIME 1mo $CURRENT_MONTH_START); do
  ledger \
      -f $LEDGER_FILE \
      --begin $(dateadd $cdate -1y) --end $cdate\
      -X GBP \
      -jsn reg \
      --plot-amount-format="$cdate %(abs(quantity(scrub(floor(display_amount)))))\n" \
      '^Income' "$@" >> graph5_yearly_income-parallel.tmp &
  ledger -f $LEDGER_FILE \
      --begin $(dateadd $cdate -1y) --end $cdate\
      -X GBP \
      -jsn reg \
      --plot-amount-format="$cdate %(abs(quantity(scrub(floor(display_amount))))) %(quantity(floor(display_amount*30)))\n" \
      '^Expenses' and not '^Expenses:Taxes' "$@" >> graph5_yearly_expense-parallel.tmp &
done
wait
sort graph5_yearly_income-parallel.tmp > graph5_yearly_income.tmp
sort graph5_yearly_expense-parallel.tmp > graph5_yearly_expense.tmp

echo "Creating file $FOLDER/graph5_yearly_inc_exp.png"
(cat <<EOF) | gnuplot
  # set terminal $LEDGER_TERM
  set terminal pngcairo size 1750,900 enhanced font 'Verdana,10'
  # set terminal canvas mousing size 1750, 900
  set output "$FOLDER/graph5_yearly_inc_exp.png"
  set xdata time
  set timefmt "%Y-%m-%d"
  set format x "%d/%m/%Y-%b"
  set format y "%.2s %c"
  set xtics nomirror scale 0 rotate by -55
  set grid back ls 12
  set title "Yearly Income and Expenses as on ${ledger_run_date}"
  set decimal locale "en_US.UTF-8"
  set ylabel "Amount"
  set rmargin 10
  set style line 1 lc rgb '#0060ad' lt 1 lw 2 pt 7 pi -1 ps 1.5
  plot \
    "graph5_yearly_income.tmp" using 1:2 with linespoints title "Income" ls 1 linecolor rgb "#ad8c11", \
                     '' using 1:2:2 with labels left font "Courier,12" rotate by 45 offset 1,1 textcolor "red" notitle, \
    "graph5_yearly_expense.tmp" using 1:2 with linespoints title "Expense" ls 1 linecolor rgb "red", \
                     '' using 1:2:(sprintf("%'g", \$2)) with labels left font "Courier,12" rotate by 45 offset 1,1 textcolor "red" notitle, \
                     '' using 1:3   with linespoints title "Expense x 30" ls 1 linecolor rgb "red"
EOF
popd
