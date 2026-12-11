#!/usr/bin/env bash
# Данные для островов cpu и ram (строки ключ=значение).
#   stats.sh cpu   загрузка (всего и по потокам), частота, температура, нагрузка, процессы, топ-3 по cpu
#   stats.sh ram   память и swap, топ-3 по памяти
#   stats.sh gpu   видеокарта (NVIDIA через nvidia-smi, AMD и Intel через sysfs), состояние игрового режима
#   stats.sh net   сеть по умолчанию (Wi-Fi или кабель): имя, сигнал, скорость, адрес, счётчики байтов, сети рядом
#   stats.sh bat   батарея и питание: заряд, статус, мощность, оставшееся время, износ, циклы, профиль питания
# Загрузка считается по двум замерам с паузой (по умолчанию 0,7 с), поэтому cpu отвечает не мгновенно, а ram сразу.
# Топ-3 считается по именам процессов: все «Web Content» браузера складываются в одну строку.
# Для проверок можно подменить: STATS_PROC (/proc), STATS_SYS (/sys), STATS_SLEEP (пауза в секундах), STATS_POWER (power.sh).
mode="${1:-cpu}"
case "$mode" in cpu|ram|gpu|net|bat) ;; *) echo "использование: stats.sh cpu|ram|gpu|net|bat" >&2; exit 1 ;; esac
export LC_ALL=C
shopt -s nullglob
P="${STATS_PROC:-/proc}"
S="${STATS_SYS:-/sys}"
pg=$(getconf PAGESIZE 2>/dev/null); pg="${pg:-4096}"

echo "mode=$mode"

# ---- gpu: выбираем самую «взрослую» видеокарту (NVIDIA, потом AMD, потом Intel) ----
num() { case "$1" in ''|*[!0-9]*) echo "" ;; *) echo "$1" ;; esac; }   # только целое, иначе пусто
gpu_stats() {
  local d vendor best="" bestv="" count=0 rank bestrank=0 v
  for d in "$S"/class/drm/card[0-9]*; do
    case "${d##*/}" in *-*) continue ;; esac            # card0-eDP-1 и прочие разъёмы это не видеокарты
    [ -e "$d/device/vendor" ] || continue
    read -r vendor < "$d/device/vendor" 2>/dev/null || continue
    count=$((count + 1))
    case "$vendor" in 0x10de) rank=3 ;; 0x1002) rank=2 ;; 0x8086) rank=1 ;; *) rank=0 ;; esac
    if [ "$rank" -gt "$bestrank" ]; then bestrank=$rank; best="$d/device"; bestv="$vendor"; fi
  done
  [ "$count" -gt 1 ] && echo "gpu_hybrid=1" || echo "gpu_hybrid=0"
  if [ -z "$best" ]; then echo "gpu_vendor=none"; echo "gpu_state=nodata"; return; fi
  local name="" util="" temp="" vu="" vt="" pw="" clk="" state="active" rs t h f
  case "$bestv" in
    0x10de)
      echo "gpu_vendor=nvidia"
      read -r rs < "$best/power/runtime_status" 2>/dev/null
      if [ "$rs" = suspended ] || [ "$rs" = suspending ]; then
        state=asleep                                   # nvidia-smi разбудил бы карту и съел батарею: не трогаем
      elif command -v nvidia-smi >/dev/null 2>&1; then
        local row
        row=$(timeout 3 nvidia-smi --query-gpu=name,utilization.gpu,temperature.gpu,memory.used,memory.total,power.draw,clocks.gr --format=csv,noheader,nounits 2>/dev/null | head -n1)
        if [ -n "$row" ]; then
          IFS=',' read -r name util temp vu vt pw clk <<< "$row"
          name=$(printf '%s' "$name" | sed -E 's/^ +| +$//g; s/NVIDIA //; s/GeForce //; s/ Laptop GPU//')
          util=$(num "$(printf '%s' "$util" | tr -d ' ')"); temp=$(num "$(printf '%s' "$temp" | tr -d ' ')")
          vu=$(num "$(printf '%s' "$vu" | tr -d ' ')"); vt=$(num "$(printf '%s' "$vt" | tr -d ' ')")
          pw=$(printf '%s' "$pw" | tr -d ' '); pw=$(num "${pw%%.*}"); clk=$(num "$(printf '%s' "$clk" | tr -d ' ')")
        else state=nodata; fi
      else state=nodata; fi
      [ -n "$name" ] || name="NVIDIA" ;;
    0x1002)
      echo "gpu_vendor=amd"
      name="AMD Radeon"
      [ -r "$best/product_name" ] && read -r name < "$best/product_name" 2>/dev/null
      read -r v < "$best/gpu_busy_percent" 2>/dev/null; util=$(num "$v")
      read -r v < "$best/mem_info_vram_used" 2>/dev/null; v=$(num "$v"); [ -n "$v" ] && vu=$((v / 1048576))
      read -r v < "$best/mem_info_vram_total" 2>/dev/null; v=$(num "$v"); [ -n "$v" ] && vt=$((v / 1048576))
      for h in "$best"/hwmon/hwmon[0-9]*; do
        read -r t < "$h/temp1_input" 2>/dev/null; t=$(num "$t"); [ -n "$t" ] && temp=$((t / 1000))
        read -r f < "$h/power1_average" 2>/dev/null; f=$(num "$f"); [ -z "$f" ] && { read -r f < "$h/power1_input" 2>/dev/null; f=$(num "$f"); }
        [ -n "$f" ] && pw=$((f / 1000000))
        read -r f < "$h/freq1_input" 2>/dev/null; f=$(num "$f"); [ -n "$f" ] && clk=$((f / 1000000))
        break
      done ;;
    *)
      echo "gpu_vendor=intel"
      name="Intel Graphics"
      for f in "$best/../gt_cur_freq_mhz" "$best/../gt/gt0/rps_cur_freq_mhz" "$best/gt/gt0/rps_cur_freq_mhz"; do
        read -r v < "$f" 2>/dev/null && { clk=$(num "$v"); [ -n "$clk" ] && break; }
      done
      for h in "$best"/hwmon/hwmon[0-9]*; do
        read -r t < "$h/temp1_input" 2>/dev/null; t=$(num "$t"); [ -n "$t" ] && temp=$((t / 1000))
        break
      done ;;
  esac
  [ -n "$temp" ] && { [ "$temp" -le 0 ] || [ "$temp" -ge 130 ]; } && temp=""
  echo "gpu_name=$name"
  echo "gpu_state=$state"
  echo "gpu=$util"
  echo "gtemp=$temp"
  echo "vram_used=$vu"
  echo "vram_total=$vt"
  echo "gpower=$pw"
  echo "gclock=$clk"
}
# ---- net: сеть по умолчанию. Скорость здесь не считается: скрипт отдаёт счётчики байтов, разность берёт остров ----
rd() { local v=""; [ -r "$1" ] && read -r v < "$1" 2>/dev/null; printf '%s' "$v"; }
net_stats() {
  local radio=none dev="" typ=none ip="" gw="" line="" t
  if command -v nmcli >/dev/null 2>&1; then
    case "$(timeout 3 nmcli radio wifi 2>/dev/null)" in enabled) radio=on ;; disabled) radio=off ;; esac
  fi
  if command -v ip >/dev/null 2>&1; then
    line=$(ip route show default 2>/dev/null | head -n1)
    gw=$(printf '%s\n' "$line" | awk '{ for (i = 1; i < NF; i++) if ($i == "via") { print $(i + 1); exit } }')
    dev=$(printf '%s\n' "$line" | awk '{ for (i = 1; i < NF; i++) if ($i == "dev") { print $(i + 1); exit } }')
    [ -n "$dev" ] && ip=$(ip -4 -o addr show dev "$dev" 2>/dev/null | awk '{ print $4; exit }')
  fi
  if [ -n "$dev" ] && command -v nmcli >/dev/null 2>&1; then
    t=$(timeout 3 nmcli -t -e no -f DEVICE,TYPE dev 2>/dev/null | awk -F: -v d="$dev" '$1 == d { print $2; exit }')
    case "$t" in wifi|ethernet) typ="$t" ;; ?*) typ=other ;; esac
  fi
  echo "net_radio=$radio"
  echo "net_dev=$dev"
  echo "net_type=$typ"
  echo "net_ip=$ip"
  echo "net_gw=$gw"
  echo "rxb=$(num "$(rd "$S/class/net/$dev/statistics/rx_bytes")")"
  echo "txb=$(num "$(rd "$S/class/net/$dev/statistics/tx_bytes")")"
  # Wi-Fi: SSID идёт последним полем, потому что в нём бывают двоеточия; сети рядом без повторов, по убыванию сигнала
  local act="ssid=
signal=
rate=
freq=
sec="
  if [ "$radio" = on ] && command -v nmcli >/dev/null 2>&1; then
    act=$(timeout 3 nmcli -t -e no -f IN-USE,SIGNAL,RATE,FREQ,SECURITY,SSID dev wifi list 2>/dev/null | awk -F: '
      {
        used = $1; sg = $2 + 0; rt = $3; fq = $4; sc = $5; ss = $6
        for (i = 7; i <= NF; i++) ss = ss ":" $i
        gsub(/[^0-9]/, "", fq); sub(/ .*/, "", rt); gsub(/[^0-9.]/, "", rt)
        if (sc == "--") sc = ""
        if (used == "*") { a_ss = ss; a_sg = sg; a_rt = rt; a_fq = fq; a_sc = sc; have = 1 }
        if (ss == "") next
        if (!(ss in best) || sg > best[ss]) { best[ss] = sg; sec[ss] = sc }
        if (used == "*") cur[ss] = 1
      }
      END {
        print "ssid=" (have ? a_ss : "")
        print "signal=" (have ? a_sg : "")
        print "rate=" (have ? a_rt : "")
        print "freq=" (have ? a_fq : "")
        print "sec=" (have ? a_sc : "")
        for (k = 1; k <= 5; k++) {
          top = ""; tv = -1
          for (s in best) if (!(s in taken) && best[s] > tv) { top = s; tv = best[s] }
          if (tv < 0) break
          taken[top] = 1
          printf "nw%d=%s\037%d\037%s\037%d\n", k, top, tv, sec[top], (top in cur) ? 1 : 0
        }
      }')
  fi
  printf '%s\n' "$act" | sed -E 's/^(ssid|signal|rate|freq|sec)=/net_\1=/'
}

# ---- bat: батарея и питание (/sys/class/power_supply). Нет батареи (стационарный ПК, виртуалка): bat=none ----
bat_stats() {
  local d t n=0 e_now=0 e_full=0 e_des=0 pw=0 volt="" cyc="" tech="" model="" mfr="" lim="" ac=0 capsum=0
  local st="" st1 s on a b c v cur
  for d in "$S"/class/power_supply/*; do
    t=$(rd "$d/type")
    case "$t" in
      Battery)
        [ "$(rd "$d/scope")" = Device ] && continue            # мышь, наушники и прочая периферия — не батарея ноутбука
        n=$((n + 1))
        a=$(num "$(rd "$d/energy_now")"); b=$(num "$(rd "$d/energy_full")"); c=$(num "$(rd "$d/energy_full_design")")
        cur=$(rd "$d/power_now"); cur=$(num "${cur#-}")
        v=$(num "$(rd "$d/voltage_now")")
        if [ -z "$a" ] || [ -z "$b" ]; then                    # у части батарей заряд в мкА·ч: переводим в мкВт·ч по напряжению
          local qa qb qc ia
          qa=$(num "$(rd "$d/charge_now")"); qb=$(num "$(rd "$d/charge_full")"); qc=$(num "$(rd "$d/charge_full_design")")
          if [ -n "$v" ] && [ -n "$qa" ] && [ -n "$qb" ]; then
            a=$((qa * v / 1000000)); b=$((qb * v / 1000000)); c=$(( ${qc:-0} * v / 1000000 ))
          fi
          ia=$(rd "$d/current_now"); ia=$(num "${ia#-}")
          [ -z "$cur" ] && [ -n "$ia" ] && [ -n "$v" ] && cur=$((ia * v / 1000000))
        fi
        e_now=$((e_now + ${a:-0})); e_full=$((e_full + ${b:-0})); e_des=$((e_des + ${c:-0})); pw=$((pw + ${cur:-0}))
        capsum=$((capsum + $(num "$(rd "$d/capacity")" | sed 's/^$/0/')))
        s=$(rd "$d/status")
        case "$s" in
          Discharging) st=Discharging ;;
          Charging) [ "$st" = Discharging ] || st=Charging ;;
          Full) case "$st" in Discharging|Charging) ;; *) st=Full ;; esac ;;
          "Not charging") case "$st" in Discharging|Charging|Full) ;; *) st="Not charging" ;; esac ;;
        esac
        if [ "$n" = 1 ]; then
          st1="$s"; volt="${v:+$((v / 1000))}"
          cyc=$(num "$(rd "$d/cycle_count")"); tech=$(rd "$d/technology"); model=$(rd "$d/model_name"); mfr=$(rd "$d/manufacturer")
          lim=$(num "$(rd "$d/charge_control_end_threshold")")
        fi ;;
      Mains|USB|USB_C|USB_PD|USB_PD_DRP|USB_CDP|USB_DCP|USB_ACA)
        on=$(rd "$d/online"); [ "$on" = 1 ] && ac=1 ;;
    esac
  done
  local profile=none ps
  ps="${STATS_POWER:-$(dirname "$0")/power.sh}"
  [ -r "$ps" ] && profile=$(timeout 3 bash "$ps" get 2>/dev/null | head -n1)
  case "$profile" in power-saver|balanced|performance) ;; *) profile=none ;; esac
  if [ "$n" = 0 ]; then
    echo "bat=none"; echo "ac=$ac"; echo "profile=$profile"
    return
  fi
  [ -n "$st" ] || st="${st1:-Unknown}"
  local pct eta=-1 health=0 mw=$((pw / 1000)) mnow=$((e_now / 1000)) mfull=$((e_full / 1000)) mdes=$((e_des / 1000))
  if [ "$mfull" -gt 0 ]; then pct=$((mnow * 100 / mfull)); else pct=$((capsum / n)); fi
  [ "$pct" -gt 100 ] && pct=100
  [ "$mdes" -gt 0 ] && health=$((mfull * 100 / mdes))
  if [ "$mw" -gt 0 ]; then
    case "$st" in
      Discharging) eta=$((mnow * 60 / mw)) ;;
      Charging) [ "$mfull" -gt "$mnow" ] && eta=$(( (mfull - mnow) * 60 / mw )) ;;
    esac
    [ "$eta" -gt 5940 ] && eta=-1                              # больше 99 часов — это не оценка, а шум датчика
  fi
  echo "bat=ok"
  echo "bat_count=$n"
  echo "bat_pct=$pct"
  echo "bat_status=$st"
  echo "bat_mw=$mw"
  echo "bat_now=$mnow"
  echo "bat_full=$mfull"
  echo "bat_design=$mdes"
  echo "bat_health=$health"
  echo "bat_eta=$eta"
  echo "bat_cycles=${cyc:--1}"
  echo "bat_mv=${volt:--1}"
  echo "bat_limit=${lim:--1}"
  echo "bat_tech=$tech"
  echo "bat_model=$model"
  echo "bat_mfr=$mfr"
  echo "ac=$ac"
  echo "profile=$profile"
}

if [ "$mode" = gpu ]; then
  gpu_stats
  # состояние игрового режима (его ведёт ~/.local/bin/game)
  gm=off; [ -r "${XDG_RUNTIME_DIR:-/tmp}/game-mode/mode" ] && read -r gm < "${XDG_RUNTIME_DIR:-/tmp}/game-mode/mode"
  echo "game=${gm:-off}"
  exit 0
fi
if [ "$mode" = net ]; then net_stats; exit 0; fi
if [ "$mode" = bat ]; then bat_stats; exit 0; fi

# Всё тяжёлое делает один awk: читает файлы сам (getline), между замерами ждёт.
# Процессы берутся из /proc/ПИД/stat, поэтому имя с пробелами или скобками разбирается по первой «) состояние ».
# Потоки ядра (размер виртуальной памяти 0), сам скрипт и его дети в топ не попадают.
procs=("$P"/[0-9]*/stat)
awk -v mode="$mode" -v sl="${STATS_SLEEP:-0.7}" -v pg="$pg" -v me="$$" -v statf="$P/stat" -v meminfo="$P/meminfo" '
function rdstat(pass,    line, f, id) {
  while ((getline line < statf) > 0) {
    if (line !~ /^cpu[0-9]* /) continue
    split(line, f, " ")
    id = f[1]
    bz[pass, id] = f[2] + f[3] + f[4] + f[7] + f[8]
    tt[pass, id] = f[2] + f[3] + f[4] + f[5] + f[6] + f[7] + f[8]
    if (pass == 1 && id != "cpu") cid[++ncore] = id
  }
  close(statf)
}
function rdprocs(pass,    i, path, line, pid, s, n, f, name) {
  for (i = 1; i < ARGC; i++) {
    path = ARGV[i]
    line = ""
    if ((getline line < path) > 0) {
      pid = line; sub(/ .*/, "", pid)
      s = line; sub(/^[0-9]+ \(/, "", s)
      if (match(s, /\) [A-Za-z] [0-9-]+ [0-9-]+ /)) {
        name = substr(s, 1, RSTART - 1)
        n = split(substr(s, RSTART + 2), f, " ")
        if (n >= 22) {
          tk[pass, pid] = f[12] + f[13]
          if (pass == 2) { nm[pid] = name; pp[pid] = f[2]; vs[pid] = f[21]; rs[pid] = f[22] }
        }
      }
    }
    close(path)
  }
}
# три самых больших значения массива: имя и число через \037 (в названиях бывает «|» и «:»)
function top(arr, pfx, mul, fmt,    r, k, best, bv, used, f) {
  f = pfx "%d=%s\037" fmt "\n"
  for (r = 1; r <= 3; r++) {
    best = ""; bv = 0
    for (k in arr) {
      if (k in used) continue
      if (arr[k] > bv || (arr[k] == bv && best != "" && k < best)) { best = k; bv = arr[k] }
    }
    if (best == "") break
    used[best] = 1
    printf f, r, best, bv * mul
  }
}
BEGIN {
  if (mode == "cpu") { rdstat(1); rdprocs(1); system("sleep " sl); rdstat(2) }
  rdprocs(2)

  if (mode == "cpu") {
    for (i = 1; i <= ncore; i++) {
      id = cid[i]
      d = tt[2, id] - tt[1, id]; b = bz[2, id] - bz[1, id]
      v = (d > 0) ? int(b * 100 / d + 0.5) : 0
      if (v < 0) v = 0
      if (v > 100) v = 100
      list = list (i > 1 ? "," : "") v
    }
    D = tt[2, "cpu"] - tt[1, "cpu"]; B = bz[2, "cpu"] - bz[1, "cpu"]
    total = (D > 0) ? int(B * 100 / D + 0.5) : 0
    if (total < 0) total = 0
    if (total > 100) total = 100
    printf "cpu=%d\ncores=%d\npercore=%s\n", total, ncore, list
  }

  for (pid in nm) {
    if (pid == me || pp[pid] == me || vs[pid] == 0) continue
    k = nm[pid]
    gsub(/[[:cntrl:]]/, "", k)
    if (k == "") continue
    if (mode == "cpu") {
      t = tk[2, pid]
      if ((1, pid) in tk) { u = tk[1, pid]; if (u <= t) t -= u }
      ac[k] += t
    } else {
      am[k] += rs[pid]
    }
  }

  if (mode == "cpu") {
    # доля от всего процессора: один занятый поток из восьми это 12,5 %, как и в общей загрузке
    top(ac, "tc", (D > 0 ? 100 / D : 0), "%.1f")
  } else {
    while ((getline line < meminfo) > 0) {
      split(line, f, " ")
      if (f[1] == "MemTotal:") mt = f[2]
      else if (f[1] == "MemFree:") mf = f[2]
      else if (f[1] == "MemAvailable:") { ma = f[2]; ha = 1 }
      else if (f[1] == "Buffers:") mb = f[2]
      else if (f[1] == "Cached:") mc = f[2]
      else if (f[1] == "SwapTotal:") stt = f[2]
      else if (f[1] == "SwapFree:") sf = f[2]
    }
    close(meminfo)
    if (!ha) ma = mf + mb + mc
    printf "memtotal=%d\nmemfree=%d\nmemavail=%d\nswaptotal=%d\nswapfree=%d\n", mt, mf, ma, stt, sf
    # резидентная память; общие страницы у разных процессов считаются в каждом, как в top
    top(am, "tm", pg / 1024, "%.0f")
  }
  exit 0
}
' "${procs[@]}"

[ "$mode" = cpu ] || exit 0

# ---- только для cpu: нагрузка, процессы, модель, частота, температура ----
read -r l1 l5 l15 rp _ < "$P/loadavg" 2>/dev/null
echo "load=${l1:-0} ${l5:-0} ${l15:-0}"
rp="${rp:-0/0}"
run=$(( ${rp%%/*} - 1 ))   # минус сам скрипт: он тоже «работает» в момент чтения
[ "$run" -ge 0 ] 2>/dev/null || run=0
echo "running=$run"
echo "procs=${rp##*/}"

model=$(awk -F: '/^model name/ { sub(/^[ \t]+/, "", $2); print $2; exit }' "$P/cpuinfo" 2>/dev/null)
model=$(printf '%s' "$model" | sed -E 's/\((R|TM)\)//g; s/ @ .*//; s/ with .*//; s/ [0-9]+-Core//; s/ (CPU|Processor)( |$)/ /g; s/ +/ /g; s/^ //; s/ $//')
echo "model=$model"

# частота: среднее по потокам из cpufreq; в виртуалке его нет, тогда «cpu MHz» из cpuinfo
fr=("$S"/devices/system/cpu/cpu[0-9]*/cpufreq/scaling_cur_freq)
freq=""
[ ${#fr[@]} -gt 0 ] && freq=$(awk '{ s += $1; n++ } END { if (n) printf "%d", s / n / 1000 }' "${fr[@]}" 2>/dev/null)
[ -n "$freq" ] || freq=$(awk -F: '/^cpu MHz/ { s += $2; n++ } END { if (n) printf "%d", s / n }' "$P/cpuinfo" 2>/dev/null)
echo "freq=${freq:-0}"
fm=("$S"/devices/system/cpu/cpu[0-9]*/cpufreq/cpuinfo_max_freq)
fmax=""
[ ${#fm[@]} -gt 0 ] && fmax=$(awk '{ if ($1 > m) m = $1 } END { if (m) printf "%d", m / 1000 }' "${fm[@]}" 2>/dev/null)
echo "fmax=${fmax:-0}"

# температура процессора: сначала датчики процессора (hwmon), потом тепловые зоны подходящего типа, иначе самая горячая зона
cpu_temp() {
  local d n v ty max=0
  for d in "$S"/class/hwmon/hwmon[0-9]*; do
    read -r n < "$d/name" 2>/dev/null || continue
    case "$n" in coretemp|k10temp|zenpower|cpu_thermal|cpu-thermal) ;; *) continue ;; esac
    read -r v < "$d/temp1_input" 2>/dev/null || continue
    case "$v" in ''|*[!0-9]*) continue ;; esac
    [ "$v" -gt 0 ] && { echo $(( v / 1000 )); return; }
  done
  for d in "$S"/class/thermal/thermal_zone[0-9]*; do
    read -r v < "$d/temp" 2>/dev/null || continue
    case "$v" in ''|*[!0-9]*) continue ;; esac
    read -r ty < "$d/type" 2>/dev/null
    case "$ty" in x86_pkg_temp|cpu*|soc*) [ "$v" -gt 0 ] && { echo $(( v / 1000 )); return; } ;; esac
    [ "$v" -gt "$max" ] && max="$v"
  done
  echo $(( max / 1000 ))
}
t=$(cpu_temp)
# датчика нет или он врёт (бывают нули и сто с лишним градусов): честно отдаём 0, остров покажет «—»
[ "$t" -gt 0 ] 2>/dev/null && [ "$t" -lt 130 ] || t=0
echo "temp=$t"
