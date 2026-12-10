#!/bin/bash
# =============================================================================
# Project - Bufferbloat Investigation
# Run all QSim experiments and generate a single CSV file.
# =============================================================================

# --- Configuration -----------------------------------------------------------
QSIM_DIR="${QSIM_DIR:-/mnt/c/sim}"
OUT="${OUT:-$PWD/results_qsim.csv}"

# Base parameters (Experiment 0)
BASE_LAM=10          # packets/s
BASE_ADIS=p          # p (Poisson) or c (constant)
BASE_PDIS=p          # p (Poisson) or c (constant)
BASE_C=100000        # link capacity (bit/s)
PSIZE=6400           # average packet size (bits)
SIMTIME="${SIMTIME:-10000}"   # simulation time (s)

# Buffer sizes to test (in packets)
KS="${KS:-1 2 5 10 20 50 100 200 500 1000 10000}"

# Values to test for each parameter
RHOS="${RHOS:-0.5 0.9 0.95 1.0 1.1}"   # Exp 1: Load (rho)
PDIS_LIST="p c"                         # Exp 2: Packet size distribution
ADIS_LIST="p c"                         # Exp 3: Arrival distribution
CAPS="${CAPS:-50000 100000 200000}"     # Exp 4: Link capacity (bit/s)

# --- Checks ------------------------------------------------------------------
if [ ! -f "$QSIM_DIR/Qsim.exe" ]; then
  echo "Error: $QSIM_DIR/Qsim.exe not found (check QSIM_DIR)." >&2
  exit 1
fi
cd "$QSIM_DIR" || exit 1

# --- Function: Run one simulation and append to CSV --------------------------
# args: exp_id param_name param_value rho_target lam adis cap pdis K
run_one() {
  local exp_id=$1 pname=$2 pval=$3 rho_target=$4 lam=$5 adis=$6 cap=$7 pdis=$8 K=$9
  local cmd="./Qsim.exe $lam $adis $cap $PSIZE $pdis $K $SIMTIME"
  local out
  out=$($cmd 2>&1 | tr -d '\r')

  echo "$out" | awk \
    -v exp_id="$exp_id" -v pname="$pname" -v pval="$pval" -v rho_target="$rho_target" \
    -v lam="$lam" -v adis="$adis" -v cap="$cap" -v psize="$PSIZE" \
    -v pdis="$pdis" -v K="$K" -v simtime="$SIMTIME" -v cmd="$cmd" '
    /^pack/                 { gsub(",", "", $2); gsub(",", "", $4); np=$2; nd=$4 }
    /^Utilization/          { u=$2 }
    /^Average Packet Delay/ { d=$4 }
    /^# of packet/          { p=$6 }
    /^Packet Drop Rate/     { dr=$4 }
    END {
      mu  = cap / psize
      rho = lam / mu
      if (u == "") {
        u="NA"; d="NA"; p="NA"; dr="NA"; np="NA"; nd="NA"; wait="NA"; thr="NA"
      } else {
        wait = d - psize / cap
        thr  = lam * (1 - dr)
      }
      printf "%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%.4f,%.4f,%s,%s,%s,%s,%s,%s,%s,%s,\"%s\"\n", \
        exp_id, pname, pval, rho_target, lam, adis, cap, psize, pdis, K, rho, mu, \
        u, d, wait, p, dr, np, nd, thr, cmd
    }' >> "$OUT"
}

# --- Function: Sweep K for a given configuration -----------------------------
# args: exp_id param_name param_value rho_target lam adis cap pdis
sweep() {
  for K in $KS; do
    echo "[$1] $2=$3 | rho_target=$4 | K=$K" >&2
    run_one "$1" "$2" "$3" "$4" "$5" "$6" "$7" "$8" "$K"
  done
}

# --- CSV Header --------------------------------------------------------------
echo "exp,param,value,rho_target,lambda,arr_dist,capacity,psize,size_dist,K,rho_calc,mu,util,delay_s,wait_s,pop,drop_rate,n_pack,n_drop,throughput_pps,cmd" > "$OUT"

# --- Exp 0: Baseline (Control) -----------------------------------------------
sweep 0 "base" "base" "0.64" "$BASE_LAM" "$BASE_ADIS" "$BASE_C" "$BASE_PDIS"

# --- Exp 1: Load (rho) -------------------------------------------------------
for rho in $RHOS; do
  # Calculate lambda to achieve target rho, rounded to nearest integer: lambda = round(rho * C / PSIZE)
  lam=$(awk -v r="$rho" -v c="$BASE_C" -v l="$PSIZE" 'BEGIN{printf "%.0f", r*c/l}')
  sweep 1 "rho" "$rho" "$rho" "$lam" "$BASE_ADIS" "$BASE_C" "$BASE_PDIS"
done

# --- Exp 2: Size distribution ------------------------------------------------
for pd in $PDIS_LIST; do
  sweep 2 "size_dist" "$pd" "0.64" "$BASE_LAM" "$BASE_ADIS" "$BASE_C" "$pd"
done

# --- Exp 3: Arrival distribution ---------------------------------------------
for ad in $ADIS_LIST; do
  sweep 3 "arr_dist" "$ad" "0.64" "$BASE_LAM" "$ad" "$BASE_C" "$BASE_PDIS"
done

# --- Exp 4: Link capacity (keep rho constant) --------------------------------
for cap in $CAPS; do
  # Calculate lambda to keep rho = 0.64, rounded to nearest integer
  lam=$(awk -v r="0.64" -v c="$cap" -v l="$PSIZE" 'BEGIN{printf "%.0f", r*c/l}')
  sweep 4 "capacity" "$cap" "0.64" "$lam" "$BASE_ADIS" "$cap" "$BASE_PDIS"
done

echo "Done. Results saved in $OUT" >&2
