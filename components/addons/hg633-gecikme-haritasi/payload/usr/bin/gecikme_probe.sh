#!/bin/sh

# Gecikme Haritasi - 5 Dakikalik Ozel IP & Hat Telemetri Probe Daemon v3.2.0 Pro
# HG633 add-on: TLS istemcisi /usr/libexec/gecikme-haritasi/curl (HG633 kaynak agacindan curl 8.23.0)
CURL=/usr/libexec/gecikme-haritasi/curl
LOCAL_VERSION="3.2.0"
PROBE_API="https://gecikmeharitasi.net/admin/probe_api.php"
TOKEN_FILE="/etc/config/gecikme_haritasi_token"
META_FILE="/etc/config/gecikme_haritasi_meta.json"
PROBE_PREF="/etc/config/gecikme_haritasi_probe"
PROBE_STATE="/tmp/gecikme_probe_status.json"
PROBE_RESULTS="/tmp/gecikme_probe_results.tsv"
PROBE_PID_FILE="/tmp/gecikme_probe.pid"
INTERVAL=300 # 5 Dakika (300 Saniye)
MAIN_PROBE_PID="$$"

if [ -f "$PROBE_PID_FILE" ]; then
    OLD_PID=$(cat "$PROBE_PID_FILE" 2>/dev/null | tr -d ' \t\r\n')

    case "$OLD_PID" in
        ''|*[!0-9]*) ;;
        *)
            if [ -r "/proc/$OLD_PID/cmdline" ]; then
                OLD_CMD=$(tr '\000' ' ' < "/proc/$OLD_PID/cmdline" 2>/dev/null)
                case "$OLD_CMD" in
                    *"/usr/bin/gecikme_probe.sh"*)
                        exit 0
                        ;;
                esac
            fi
            ;;
    esac
fi

echo "$MAIN_PROBE_PID" > "$PROBE_PID_FILE"

validate_target() {
    case "$1" in
        *[!A-Za-z0-9._:-]*|"") return 1 ;;
        -*) return 1 ;;
        *) return 0 ;;
    esac
}

write_probe_state() {
    ONLINE_BOOL="$1"
    HB_TEXT=$(printf '%s' "$2" | sed -e 's/\\/\\\\/g' -e 's/"/\\"/g' | tr -d '\r\n\t')
    TC_VAL="${3:-0}"
    case "$TC_VAL" in
        *[!0-9]*|"") TC_VAL=0 ;;
    esac
    TMP_ST="/tmp/gecikme_probe_state_$$.json"
    umask 077
    cat << STEOF > "$TMP_ST"
{"online":$ONLINE_BOOL,"last_hb":"$HB_TEXT","target_count":$TC_VAL}
STEOF
    mv -f "$TMP_ST" "$PROBE_STATE" 2>/dev/null
}

cleanup_probe() {
    trap - INT TERM EXIT

    rm -f "/tmp/gecikme_probe_tsv_$$" "/tmp/gecikme_probe_targets_$$" "/tmp/gecikme_probe_state_$$.json" 2>/dev/null

    CUR_P=$(cat "$PROBE_PID_FILE" 2>/dev/null | tr -d ' \t\r\n')
    [ "$CUR_P" = "$MAIN_PROBE_PID" ] && rm -f "$PROBE_PID_FILE" 2>/dev/null

    if [ -f "$REMOTE_PID_FILE" ]; then
        R_PID=$(cat "$REMOTE_PID_FILE" 2>/dev/null | tr -d ' \t\r\n')

        case "$R_PID" in
            ''|*[!0-9]*|0|1)
                rm -f "$REMOTE_PID_FILE" 2>/dev/null
                ;;
            *)
                if [ "$R_PID" != "$MAIN_PROBE_PID" ]; then
                    if [ -r "/proc/$R_PID/cmdline" ]; then
                        R_CMD=$(tr '\000' ' ' < "/proc/$R_PID/cmdline" 2>/dev/null)
                        R_PPID=$(awk '/^PPid:/ {print $2; exit}' "/proc/$R_PID/status" 2>/dev/null)

                        case "$R_CMD" in
                            *"/usr/bin/gecikme_probe.sh"*)
                                if [ "$R_PPID" = "$MAIN_PROBE_PID" ] || [ "$R_PPID" = "1" ]; then
                                    kill -TERM "$R_PID" 2>/dev/null
                                    rm -f "$REMOTE_PID_FILE" 2>/dev/null
                                fi
                                ;;
                            *)
                                rm -f "$REMOTE_PID_FILE" 2>/dev/null
                                ;;
                        esac
                    else
                        rm -f "$REMOTE_PID_FILE" 2>/dev/null
                    fi
                else
                    rm -f "$REMOTE_PID_FILE" 2>/dev/null
                fi
                ;;
        esac
    fi

    exit 0
}
trap cleanup_probe INT TERM EXIT

PING_HAS_4=0
if ping -4 -c 1 -W 1 127.0.0.1 >/dev/null 2>&1; then
    PING_HAS_4=1
fi

get_loss() {
    L=$(printf '%s\n' "$1" | sed -nr 's/.* ([0-9]+([.][0-9]+)?)% packet loss.*/\1/p' | tail -n 1)
    [ -z "$L" ] && L="100"
    awk -v l="$L" 'BEGIN { printf "%.0f", l + 0 }'
}

get_avg() {
    A=$(printf '%s\n' "$1" | sed -nr 's#.*= *[0-9.]+/([0-9.]+)/[0-9.]+.*#\1#p' | tail -n 1)
    [ -z "$A" ] && A="999"
    awk -v v="$A" 'BEGIN { val = v + 0; if (val <= 0) val = 1; printf "%.0f", val }'
}

do_ping() {
    if ! validate_target "$1"; then
        return 1
    fi
    if [ "$PING_HAS_4" -eq 1 ]; then
        ping -4 -c 3 -W 2 "$1" 2>/dev/null
    else
        ping -c 3 -W 2 "$1" 2>/dev/null
    fi
}

MODEL=$(cat /tmp/sysinfo/model 2>/dev/null | tr -d '\r\n')
[ -z "$MODEL" ] && MODEL=$(uname -n 2>/dev/null | tr -d '\r\n')
[ -z "$MODEL" ] && MODEL="OpenWrt Cihaz"
CIHAZ_MODEL_TEMIZ=$(printf '%s' "$MODEL" | tr -cd 'A-Za-z0-9')
[ -z "$CIHAZ_MODEL_TEMIZ" ] && CIHAZ_MODEL_TEMIZ="OPENWRT"
CIHAZ_MODEL_TEMIZ=$(printf '%s' "$CIHAZ_MODEL_TEMIZ" | cut -c1-16 | tr 'a-z' 'A-Z')
CIHAZ_MODEL_HASH=$(printf '%s' "$MODEL" | md5sum 2>/dev/null | cut -c1-6)
[ -z "$CIHAZ_MODEL_HASH" ] && CIHAZ_MODEL_HASH="000000"
DEVICE_ID_FILE="/etc/config/gecikme_haritasi_device_id"

CIHAZ_ID=""

if [ -s "$DEVICE_ID_FILE" ]; then
    CIHAZ_ID=$(tr -cd 'A-Za-z0-9._-' < "$DEVICE_ID_FILE" | head -c 64)
fi

if [ -z "$CIHAZ_ID" ]; then
    DEVICE_RANDOM=$(cat /proc/sys/kernel/random/uuid 2>/dev/null | tr -d ':-')

    if [ -z "$DEVICE_RANDOM" ]; then
        echo "HATA: Benzersiz cihaz kimliği üretilemedi."
        exit 1
    fi

    CIHAZ_ID="DEV-${DEVICE_RANDOM}"

    printf '%s\n' "$CIHAZ_ID" > "$DEVICE_ID_FILE"
    chmod 600 "$DEVICE_ID_FILE"
fi

# HG633: hat / PPPoE telemetrisi (3.2.0). Bu cihazda ubus, iproute2 ve
# logread yok; bilgiler /proc ve ifconfig'ten okunur.
PPPOE_CACHE="/tmp/gecikme_pppoe_cache"
collect_line_telemetry() {
    TEL_WAN_IP=""
    TEL_PPPOE_CONN=""
    TEL_PPPOE_UPTIME=""
    TEL_PPPOE_SID=""
    TEL_PPPOE_REMOTE=""
    TEL_WAN_LINK=""
    TEL_WAN_SPEED=""   # 2.6.30 cekirdeginde /sys/class/net/*/speed yok

    DEF_DEV=$(awk '$2=="00000000" {print $1; exit}' /proc/net/route 2>/dev/null)
    if [ -n "$DEF_DEV" ]; then
        TEL_WAN_IP=$(ifconfig "$DEF_DEV" 2>/dev/null | sed -n 's/.*inet addr:\([0-9.]*\).*/\1/p' | head -n 1)
    fi

    # /proc/net/pppoe: "Id Address Device". Oturum numarasi cekirdekte ag bayt
    # sirasinda tutulup oldugu gibi %08X ile yaziliyor; bu cihaz little-endian
    # oldugu icin son iki bayt yer degistirmeli (0x1234 -> "00003412").
    PPP_LINE=$(awk 'NR==2 {print $1, $2, $3; exit}' /proc/net/pppoe 2>/dev/null)
    case "$DEF_DEV" in
        pppoe-*|ppp*) ;;
        *) [ -z "$PPP_LINE" ] && return 0 ;;
    esac

    PPP_IP=$(ifconfig pppoe-wan 2>/dev/null | sed -n 's/.*inet addr:\([0-9.]*\).*/\1/p' | head -n 1)
    [ -z "$TEL_WAN_IP" ] && TEL_WAN_IP="$PPP_IP"
    if [ -n "$PPP_IP" ]; then TEL_PPPOE_CONN="1"; else TEL_PPPOE_CONN="0"; fi

    set -- $PPP_LINE
    P_HEX="$1"; P_MAC="$2"; P_DEV="$3"
    case "$P_HEX" in
        [0-9A-Fa-f][0-9A-Fa-f][0-9A-Fa-f][0-9A-Fa-f][0-9A-Fa-f][0-9A-Fa-f][0-9A-Fa-f][0-9A-Fa-f])
            P_LOW=${P_HEX#????}
            P_SW="${P_LOW#??}${P_LOW%??}"
            P_SID=$(printf '%d' "0x$P_SW" 2>/dev/null)
            [ -n "$P_SID" ] && [ "$P_SID" -gt 0 ] 2>/dev/null && TEL_PPPOE_SID="$P_SID"
            ;;
    esac
    case "$P_MAC" in
        [0-9A-Fa-f][0-9A-Fa-f]:*:*:*:*:*) TEL_PPPOE_REMOTE="$P_MAC" ;;
    esac
    P_BASE=${P_DEV%%.*}
    if [ -n "$P_BASE" ] && [ -r "/sys/class/net/$P_BASE/carrier" ]; then
        case "$(cat "/sys/class/net/$P_BASE/carrier" 2>/dev/null)" in
            1) TEL_WAN_LINK="1" ;;
            0) TEL_WAN_LINK="0" ;;
        esac
    fi

    # Oturum suresi: pppd "persist" ile ayni surecte yeniden baglanir, bu
    # yuzden surec yasi yetmez. Oturum (arayuz, SID, IP) degisince sayac
    # sifirlanir; ilk gorulen oturum icin pppd baslangici tahmin olarak alinir.
    if [ "$TEL_PPPOE_CONN" = "1" ]; then
        NOW_UP=$(awk '{print int($1)}' /proc/uptime 2>/dev/null)
        P_IDX=$(cat /sys/class/net/pppoe-wan/ifindex 2>/dev/null)
        P_KEY="${P_IDX}-${TEL_PPPOE_SID}-${PPP_IP}"
        C_KEY=""; C_START=""
        [ -f "$PPPOE_CACHE" ] && read -r C_KEY C_START < "$PPPOE_CACHE" 2>/dev/null
        if [ "$C_KEY" = "$P_KEY" ] && [ -n "$C_START" ]; then
            P_START="$C_START"
        elif [ -n "$C_KEY" ]; then
            P_START="$NOW_UP"
        else
            P_START="$NOW_UP"
            PPPD_PID=$(pidof pppd 2>/dev/null | awk '{print $1}')
            if [ -n "$PPPD_PID" ]; then
                P_ST=$(awk '{print $22}' "/proc/$PPPD_PID/stat" 2>/dev/null)
                case "$P_ST" in
                    ''|*[!0-9]*) ;;
                    *) P_START=$(( P_ST / 100 )) ;;   # USER_HZ=100
                esac
            fi
        fi
        case "$P_START" in ''|*[!0-9]*) P_START="$NOW_UP" ;; esac
        printf '%s %s\n' "$P_KEY" "$P_START" > "$PPPOE_CACHE" 2>/dev/null
        TEL_PPPOE_UPTIME=$(( NOW_UP - P_START ))
        [ "$TEL_PPPOE_UPTIME" -lt 0 ] 2>/dev/null && TEL_PPPOE_UPTIME=0
    else
        TEL_PPPOE_UPTIME="0"
        rm -f "$PPPOE_CACHE" 2>/dev/null
    fi
    return 0
}

is_private_ip() {
    case "$1" in
        10.*|192.168.*|127.*|169.254.*) return 0 ;;
        172.1[6-9].*|172.2[0-9].*|172.3[0-1].*) return 0 ;;
        *) return 1 ;;
    esac
}

is_cgnat_ip() {
    case "$1" in
        100.6[4-9].*|100.[7-9][0-9].*|100.1[0-1][0-9].*|100.12[0-7].*) return 0 ;;
        *) return 1 ;;
    esac
}

REMOTE_PID_FILE="/tmp/gecikme_probe_remote.pid"
REMOTE_POLL_INTERVAL=60         # HG633: TLS ve CPU yukunu azaltmak icin 60 sn
REMOTE_POLL_INTERVAL_HATA=30    # Hata/token yok/servis kapali durumunda bekleme
REMOTE_MAX_SURE=25              # Tek bir uzak gorev icin maksimum calisma suresi (sn)
REMOTE_PING_COUNT=4             # SABIT - kullanicidan parametre alinmaz
REMOTE_PING_TIMEOUT=2
REMOTE_TRACE_MAX_HOPS=15        # SABIT - kullanicidan parametre alinmaz
REMOTE_TRACE_WAIT=2

remote_json_escape() {
    printf '%s' "$1" | sed -e 's/\\/\\\\/g' -e 's/"/\\"/g' | tr -d '\r\n\t'
}

# Duzeltme 3: Oktal IPv4 (orn. 012.0.0.1 / 0177.0.0.1) ve >255 oktet engellemesi
remote_is_ipv4() {
    case "$1" in
        *.*.*.*)
            printf '%s\n' "$1" | awk -F. '
                NF != 4 { exit 1 }
                {
                    for (i = 1; i <= 4; i++) {
                        if ($i !~ /^[0-9]{1,3}$/) exit 1
                        if ($i ~ /^0[0-9]/) exit 1
                        if ($i + 0 > 255) exit 1
                    }
                }
            '
            ;;
        *) return 1 ;;
    esac
}

remote_is_ipv6() {
    case "$1" in
        *:*) return 0 ;;
        *) return 1 ;;
    esac
}

remote_is_blocked_ipv4() {
    IP="$1"
    O1=$(printf '%s' "$IP" | cut -d. -f1)
    O2=$(printf '%s' "$IP" | cut -d. -f2)
    case "$O1" in ''|*[!0-9]*) return 0 ;; esac
    case "$O2" in ''|*[!0-9]*) return 0 ;; esac
    [ "$O1" -eq 0 ] && return 0                                             # 0.0.0.0/8
    [ "$O1" -eq 10 ] && return 0                                            # 10.0.0.0/8
    [ "$O1" -eq 127 ] && return 0                                           # 127.0.0.0/8 loopback
    [ "$O1" -eq 100 ] && [ "$O2" -ge 64 ] && [ "$O2" -le 127 ] && return 0  # 100.64.0.0/10 CGNAT
    [ "$O1" -eq 169 ] && [ "$O2" -eq 254 ] && return 0                      # 169.254.0.0/16 link-local
    [ "$O1" -eq 172 ] && [ "$O2" -ge 16 ] && [ "$O2" -le 31 ] && return 0  # 172.16.0.0/12
    [ "$O1" -eq 192 ] && [ "$O2" -eq 168 ] && return 0                      # 192.168.0.0/16
    [ "$O1" -eq 192 ] && [ "$O2" -eq 0 ] && return 0                        # 192.0.0.0/24, 192.0.2.0/24
    [ "$O1" -eq 198 ] && [ "$O2" -ge 18 ] && [ "$O2" -le 19 ] && return 0  # 198.18.0.0/15 benchmark
    [ "$O1" -eq 198 ] && [ "$O2" -eq 51 ] && return 0                       # 198.51.100.0/24
    [ "$O1" -eq 203 ] && [ "$O2" -eq 0 ] && return 0                        # 203.0.113.0/24
    [ "$O1" -ge 224 ] && return 0                                           # 224.0.0.0/4 multicast + rezerve
    return 1
}

# Duzeltme 3: Sifir dolgulu IPv6 loopback (0::1, ::01, 0:0:0:0:0:0:0:1) ve IPv4-mapped engellemesi
remote_is_blocked_ipv6() {
    IP_LOWER=$(printf '%s' "$1" | tr 'A-Z' 'a-z')
    IP_STRIPPED=$(printf '%s' "$IP_LOWER" | tr -d ':0')
    if [ -z "$IP_STRIPPED" ] || [ "$IP_STRIPPED" = "1" ]; then
        return 0
    fi
    case "$IP_LOWER" in
        ::1|::1/*|::) return 0 ;;
        fe8*|fe9*|fea*|feb*) return 0 ;;   # fe80::/10 link-local
        fc*|fd*) return 0 ;;               # fc00::/7 ULA (ozel)
        ff*) return 0 ;;                   # ff00::/8 multicast
        ::ffff:*|0*:ffff:*) return 0 ;;    # IPv4-mapped IPv6
        *) return 1 ;;
    esac
}

remote_is_blocked_ip() {
    if remote_is_ipv6 "$1"; then
        remote_is_blocked_ipv6 "$1"
    else
        remote_is_blocked_ipv4 "$1"
    fi
}

remote_coz_ve_dogrula() {
    HEDEF="$1"

    if remote_is_ipv4 "$HEDEF" || remote_is_ipv6 "$HEDEF"; then
        remote_is_blocked_ip "$HEDEF" && return 1
        printf '%s' "$HEDEF"
        return 0
    fi

    # Nokta icerip gecerli IPv4 olmayan (orn. 012.0.0.1 gibi oktal IP) girdilerin
    # nslookup'a dusup yerel IP olarak cozulmesini engelle
    case "$HEDEF" in
        *[!0-9.]*) ;;
        *) return 1 ;;
    esac

    command -v nslookup >/dev/null 2>&1 || return 1

    NS_OUT=$(nslookup "$HEDEF" 2>/dev/null)
    ADAYLAR=$(printf '%s\n' "$NS_OUT" | awk '/^Address/{c++; if(c>1){print $NF}}')
    [ -z "$ADAYLAR" ] && return 1

    GECERLI_IP=""
    while IFS= read -r AIP; do
        [ -z "$AIP" ] && continue
        if remote_is_ipv4 "$AIP" || remote_is_ipv6 "$AIP"; then
            if remote_is_blocked_ip "$AIP"; then
                return 1
            fi
            [ -z "$GECERLI_IP" ] && GECERLI_IP="$AIP"
        else
            return 1
        fi
    done <<EOF_ADAYLAR
$ADAYLAR
EOF_ADAYLAR

    [ -z "$GECERLI_IP" ] && return 1
    printf '%s' "$GECERLI_IP"
    return 0
}

remote_trace_mode_tespit() {
    if command -v mtr >/dev/null 2>&1; then
        echo "mtr"
    elif command -v traceroute >/dev/null 2>&1 && traceroute -I -n -m 1 -w 1 -q 1 127.0.0.1 >/dev/null 2>&1; then
        echo "traceroute-icmp"
    elif command -v busybox >/dev/null 2>&1 && busybox traceroute -I -n -m 1 -w 1 -q 1 127.0.0.1 >/dev/null 2>&1; then
        echo "busybox-traceroute-icmp"
    elif command -v traceroute >/dev/null 2>&1; then
        echo "traceroute"
    elif command -v busybox >/dev/null 2>&1 && busybox --list 2>/dev/null | grep -qx "traceroute"; then
        echo "busybox-traceroute"
    elif command -v tracepath >/dev/null 2>&1; then
        echo "tracepath"
    else
        echo ""
    fi
}

remote_timeout_cmd() {
    SURE="$1"; shift
    if command -v timeout >/dev/null 2>&1; then
        timeout -s KILL "$SURE" "$@"
    else
        "$@"
    fi
}

remote_sonuc_gonder() {
    T_ID="$1"; T_DURUM="$2"; T_SONUC="$3"
    [ -f "$TOKEN_FILE" ] || return
    T_TOKEN=$(cat "$TOKEN_FILE" 2>/dev/null | tr -cd 'A-Za-z0-9._-')
    [ -z "$T_TOKEN" ] && return

    "$CURL" -fsS --connect-timeout 5 --max-time 15 --max-filesize 65536 -X POST \
        -H "X-Gecikme-App: Harita2026Secure" \
        --data-urlencode "act=submit_remote_result" \
        --data-urlencode "auth_token=$T_TOKEN" \
        --data-urlencode "cihaz_id=$CIHAZ_ID" \
        --data-urlencode "task_id=$T_ID" \
        --data-urlencode "version=$LOCAL_VERSION" \
        --data-urlencode "durum=$T_DURUM" \
        --data-urlencode "sonuc=$T_SONUC" \
        "$PROBE_API" >/dev/null 2>&1
}

remote_gorev_calistir() {
    TASK_ID="$1"
    KOMUT="$2"
    HEDEF_HAM="$3"

    DOGRULANMIS_IP=$(remote_coz_ve_dogrula "$HEDEF_HAM")
    if [ -z "$DOGRULANMIS_IP" ]; then
        remote_sonuc_gonder "$TASK_ID" "basarisiz" "{\"hata\":\"Hedef gecersiz veya ozel/rezerve bir adrese isaret ediyor\"}"
        return
    fi

    case "$KOMUT" in
        ping)
            RAW=$(remote_timeout_cmd "$REMOTE_MAX_SURE" ping -c "$REMOTE_PING_COUNT" -W "$REMOTE_PING_TIMEOUT" "$DOGRULANMIS_IP" 2>&1)

            GONDERILEN=$(printf '%s\n' "$RAW" | sed -nr 's/.*([0-9]+) packets transmitted.*/\1/p' | head -n1)
            ALINAN=$(printf '%s\n' "$RAW" | sed -nr 's/.*transmitted, ([0-9]+) (packets )?received.*/\1/p' | head -n1)
            KAYIP=$(printf '%s\n' "$RAW" | sed -nr 's/.* ([0-9]+([.][0-9]+)?)% packet loss.*/\1/p' | head -n1)
            MIN=$(printf '%s\n' "$RAW" | sed -nr 's#.*= *([0-9.]+)/[0-9.]+/[0-9.]+.*#\1#p' | head -n1)
            AVG=$(printf '%s\n' "$RAW" | sed -nr 's#.*= *[0-9.]+/([0-9.]+)/[0-9.]+.*#\1#p' | head -n1)
            MAX=$(printf '%s\n' "$RAW" | sed -nr 's#.*= *[0-9.]+/[0-9.]+/([0-9.]+).*#\1#p' | head -n1)

            [ -z "$GONDERILEN" ] && GONDERILEN=0
            [ -z "$ALINAN" ] && ALINAN=0
            [ -z "$KAYIP" ] && KAYIP=100
            [ -z "$MIN" ] && MIN=0
            [ -z "$AVG" ] && AVG=0
            [ -z "$MAX" ] && MAX=0

            RAW_ESC=$(remote_json_escape "$RAW")
            HEDEF_ESC=$(remote_json_escape "$DOGRULANMIS_IP")
            SONUC_JSON="{\"tip\":\"ping\",\"hedef\":\"$HEDEF_ESC\",\"gonderilen\":$GONDERILEN,\"alinan\":$ALINAN,\"kayip_yuzde\":$KAYIP,\"min_ms\":$MIN,\"ort_ms\":$AVG,\"maks_ms\":$MAX,\"ham\":\"$RAW_ESC\"}"

            if [ "$ALINAN" -gt 0 ] 2>/dev/null; then
                remote_sonuc_gonder "$TASK_ID" "tamamlandi" "$SONUC_JSON"
            else
                remote_sonuc_gonder "$TASK_ID" "basarisiz" "$SONUC_JSON"
            fi
            ;;

        traceroute)
            TMODE=$(remote_trace_mode_tespit)
            if [ -z "$TMODE" ]; then
                remote_sonuc_gonder "$TASK_ID" "basarisiz" "{\"hata\":\"Cihazda traceroute araci bulunamadi\"}"
                return
            fi

BASLANGIC=$(date +%s)
            case "$TMODE" in
                mtr)
                    MTR_RAW=$(remote_timeout_cmd "$REMOTE_MAX_SURE" mtr -r -c 1 -n -m "$REMOTE_TRACE_MAX_HOPS" "$DOGRULANMIS_IP" 2>/dev/null)
                    if printf '%s\n' "$MTR_RAW" | grep -qE '^[[:space:]]*[0-9]+\.\|--'; then
                        RAW=$(printf '%s\n' "$MTR_RAW" | awk -v target="$DOGRULANMIS_IP" -v max_hops="$REMOTE_TRACE_MAX_HOPS" '
                            BEGIN { printf "traceroute to %s (%s), %s hops max, ICMP mode\n", target, target, max_hops }
                            /^[[:space:]]*[0-9]+\.\|--/ {
                                hop = $1; sub(/\.\|--.*/, "", hop)
                                ip = $2; ms = $5
                                if (ip == "???" || ip == "") printf " %2d  *\n", hop
                                else printf " %2d  %s (%s)  %s ms\n", hop, ip, ip, ms
                            }
                        ')
                    else
                        RAW=$(remote_timeout_cmd "$REMOTE_MAX_SURE" traceroute -I -n -m "$REMOTE_TRACE_MAX_HOPS" -w "$REMOTE_TRACE_WAIT" -q 1 "$DOGRULANMIS_IP" 2>&1)
                    fi
                    ;;
                traceroute-icmp)
                    RAW=$(remote_timeout_cmd "$REMOTE_MAX_SURE" traceroute -I -n -m "$REMOTE_TRACE_MAX_HOPS" -w "$REMOTE_TRACE_WAIT" -q 1 "$DOGRULANMIS_IP" 2>&1)
                    ;;
                busybox-traceroute-icmp)
                    RAW=$(remote_timeout_cmd "$REMOTE_MAX_SURE" busybox traceroute -I -n -m "$REMOTE_TRACE_MAX_HOPS" -w "$REMOTE_TRACE_WAIT" -q 1 "$DOGRULANMIS_IP" 2>&1)
                    ;;
                traceroute)
                    RAW=$(remote_timeout_cmd "$REMOTE_MAX_SURE" traceroute -n -m "$REMOTE_TRACE_MAX_HOPS" -w "$REMOTE_TRACE_WAIT" -q 1 "$DOGRULANMIS_IP" 2>&1)
                    ;;
busybox-traceroute)
                    RAW=$(remote_timeout_cmd "$REMOTE_MAX_SURE" busybox traceroute -n -m "$REMOTE_TRACE_MAX_HOPS" -w "$REMOTE_TRACE_WAIT" -q 1 "$DOGRULANMIS_IP" 2>&1)
                    ;;
                tracepath)
                    RAW=$(remote_timeout_cmd "$REMOTE_MAX_SURE" tracepath -n -m "$REMOTE_TRACE_MAX_HOPS" "$DOGRULANMIS_IP" 2>&1)
                    ;;
            esac
            BITIS=$(date +%s)
            SURE_SN=$((BITIS - BASLANGIC))
            HOP_SAYISI=$(printf '%s\n' "$RAW" | grep -cE '^[[:space:]]*[0-9]+[[:space:]]')

            RAW_ESC=$(remote_json_escape "$RAW")
            HEDEF_ESC=$(remote_json_escape "$DOGRULANMIS_IP")
            SONUC_JSON="{\"tip\":\"traceroute\",\"hedef\":\"$HEDEF_ESC\",\"hop_sayisi\":$HOP_SAYISI,\"sure_sn\":$SURE_SN,\"ham\":\"$RAW_ESC\"}"

            if [ -n "$RAW" ]; then
                remote_sonuc_gonder "$TASK_ID" "tamamlandi" "$SONUC_JSON"
            else
                remote_sonuc_gonder "$TASK_ID" "basarisiz" "$SONUC_JSON"
            fi
            ;;

        *)
            remote_sonuc_gonder "$TASK_ID" "basarisiz" "{\"hata\":\"Desteklenmeyen komut\"}"
            ;;
    esac
}

remote_gorev_dongusu() {
    trap 'rm -f "$REMOTE_PID_FILE" 2>/dev/null; exit 0' INT TERM EXIT

    while true; do
        # Duzeltme 1: Ana surec sonlandiysa veya servis disabled yapildiysa yetim kalmadan cik
        if [ ! -f "$PROBE_PID_FILE" ] || [ "$(cat "$PROBE_PID_FILE" 2>/dev/null | tr -d ' \t\r\n')" != "$MAIN_PROBE_PID" ] || ! kill -0 "$MAIN_PROBE_PID" 2>/dev/null; then
            rm -f "$REMOTE_PID_FILE" 2>/dev/null
            exit 0
        fi

        if [ -f "$PROBE_PREF" ] && [ "$(cat "$PROBE_PREF" 2>/dev/null | tr -d ' \t\r\n')" = "disabled" ]; then
            rm -f "$REMOTE_PID_FILE" 2>/dev/null
            exit 0
        fi

        if [ ! -f "$TOKEN_FILE" ]; then
            sleep "$REMOTE_POLL_INTERVAL_HATA"
            continue
        fi
        R_TOKEN=$(cat "$TOKEN_FILE" 2>/dev/null | tr -cd 'A-Za-z0-9._-')
        if [ -z "$R_TOKEN" ]; then
            sleep "$REMOTE_POLL_INTERVAL_HATA"
            continue
        fi

        YANIT=$("$CURL" -fsS --connect-timeout 5 --max-time 15 --max-filesize 65536 -X POST \
            -H "X-Gecikme-App: Harita2026Secure" \
            --data-urlencode "act=get_remote_tasks" \
            --data-urlencode "auth_token=$R_TOKEN" \
            --data-urlencode "cihaz_id=$CIHAZ_ID" \
            "$PROBE_API" 2>/dev/null | tr -d '\r')

        case "$YANIT" in
            TASK\|*)
                T_ID=$(printf '%s' "$YANIT" | cut -d'|' -f2)
                T_KOMUT=$(printf '%s' "$YANIT" | cut -d'|' -f3)
                T_HEDEF=$(printf '%s' "$YANIT" | cut -d'|' -f4)
                case "$T_ID" in
                    ''|*[!0-9]*) ;;
                    *)
                        if [ -n "$T_KOMUT" ] && [ -n "$T_HEDEF" ]; then
                            remote_gorev_calistir "$T_ID" "$T_KOMUT" "$T_HEDEF"
                        fi
                        ;;
                esac
                sleep "$REMOTE_POLL_INTERVAL"
                ;;
            NONE)
                sleep "$REMOTE_POLL_INTERVAL"
                ;;
            *)
                sleep "$REMOTE_POLL_INTERVAL_HATA"
                ;;
        esac
    done
}

remote_dongu_baslat() {
    if [ -f "$REMOTE_PID_FILE" ]; then
        ESKI_PID=$(cat "$REMOTE_PID_FILE" 2>/dev/null | tr -d ' \t\r\n')

        case "$ESKI_PID" in
            ''|*[!0-9]*|0|1)
                rm -f "$REMOTE_PID_FILE" 2>/dev/null
                ;;
            *)
                if [ -r "/proc/$ESKI_PID/cmdline" ]; then
                    ESKI_CMD=$(tr '\000' ' ' < "/proc/$ESKI_PID/cmdline" 2>/dev/null)
                    ESKI_PPID=$(awk '/^PPid:/ {print $2; exit}' "/proc/$ESKI_PID/status" 2>/dev/null)

                    case "$ESKI_CMD" in
                        *"/usr/bin/gecikme_probe.sh"*)
                            if [ "$ESKI_PPID" = "$MAIN_PROBE_PID" ]; then
                                return 0
                            fi

                            if [ "$ESKI_PPID" != "1" ]; then
                                return 0
                            fi

                            kill -TERM "$ESKI_PID" 2>/dev/null

                            for i in 1 2 3 4 5; do
                                if [ ! -r "/proc/$ESKI_PID/cmdline" ]; then
                                    break
                                fi

                                GUNCEL_CMD=$(tr '\000' ' ' < "/proc/$ESKI_PID/cmdline" 2>/dev/null)

                                case "$GUNCEL_CMD" in
                                    *"/usr/bin/gecikme_probe.sh"*)
                                        sleep 1
                                        ;;
                                    *)
                                        break
                                        ;;
                                esac
                            done

                            if [ -r "/proc/$ESKI_PID/cmdline" ]; then
                                GUNCEL_CMD=$(tr '\000' ' ' < "/proc/$ESKI_PID/cmdline" 2>/dev/null)
                                GUNCEL_PPID=$(awk '/^PPid:/ {print $2; exit}' "/proc/$ESKI_PID/status" 2>/dev/null)

                                case "$GUNCEL_CMD" in
                                    *"/usr/bin/gecikme_probe.sh"*)
                                        if [ "$GUNCEL_PPID" = "1" ]; then
                                            kill -KILL "$ESKI_PID" 2>/dev/null
                                            sleep 1
                                        fi
                                        ;;
                                esac
                            fi

                            if [ -r "/proc/$ESKI_PID/cmdline" ]; then
                                GUNCEL_CMD=$(tr '\000' ' ' < "/proc/$ESKI_PID/cmdline" 2>/dev/null)

                                case "$GUNCEL_CMD" in
                                    *"/usr/bin/gecikme_probe.sh"*)
                                        return 1
                                        ;;
                                esac
                            fi

                            rm -f "$REMOTE_PID_FILE" 2>/dev/null
                            ;;

                        *)
                            rm -f "$REMOTE_PID_FILE" 2>/dev/null
                            ;;
                    esac
                else
                    rm -f "$REMOTE_PID_FILE" 2>/dev/null
                fi
                ;;
        esac
    fi

    remote_gorev_dongusu &
    REMOTE_CHILD_PID=$!
    echo "$REMOTE_CHILD_PID" > "$REMOTE_PID_FILE"
}

remote_dongu_baslat
write_probe_state "true" "Ilk Test Yapiliyor..." 0

while true; do
    if [ -f "$PROBE_PREF" ] && [ "$(cat "$PROBE_PREF" 2>/dev/null | tr -d ' \t\r\n')" = "disabled" ]; then
        write_probe_state "false" "Kullanici Tarafindan Kapali" 0
        exit 0
    fi

    if [ ! -f "$TOKEN_FILE" ]; then
        write_probe_state "false" "Token Bekleniyor" 0
        sleep 15
        continue
    fi

    TOKEN=$(cat "$TOKEN_FILE" 2>/dev/null | tr -cd 'A-Za-z0-9._-')
    if [ -z "$TOKEN" ]; then
        write_probe_state "false" "Token Bekleniyor" 0
        sleep 15
        continue
    fi

    # Duzeltme 4: Boyut siniri (--max-filesize 65536) eklendi
    TARGETS_RAW=$("$CURL" -fsS --connect-timeout 5 --max-time 15 --max-filesize 65536 \
        -H "X-Gecikme-App: Harita2026Secure" \
        "${PROBE_API}?act=get_targets" 2>/dev/null | tr -d '\r')

    if [ -z "$TARGETS_RAW" ] || printf '%s\n' "$TARGETS_RAW" | grep -qiE '404|<!doctype|<html|^ERR'; then
        NOW_HB=$(date '+%H:%M:%S')
        write_probe_state "false" "Hedef Listesi Alinamadi ($NOW_HB)" 0
        sleep 60
        continue
    fi

    UPTIME=$(awk '{printf "%.0f", $1}' /proc/uptime 2>/dev/null || echo 0)
    DEF_ROUTE="default via $(ifconfig pppoe-wan 2>/dev/null | sed -n 's/.*P-t-P:\([0-9.]*\).*/\1/p' | head -n 1) dev pppoe-wan"
    IP_GW=$(printf '%s\n' "$DEF_ROUTE" | awk '/via/ {for(i=1;i<=NF;i++) if($i=="via") {print $(i+1); exit}}')
    DEV_CAND=$(printf '%s\n' "$DEF_ROUTE" | awk '/dev/ {for(i=1;i<=NF;i++) if($i=="dev") {print $(i+1); exit}}')

    if [ -z "$IP_GW" ] && [ -n "$DEV_CAND" ]; then
        IP_GW=$(ifconfig pppoe-wan 2>/dev/null | sed -n 's/.*P-t-P:\([0-9.]*\).*/\1/p' | head -n 1)
    fi
    if [ -z "$IP_GW" ] || ! validate_target "$IP_GW"; then
        IP_GW="192.168.1.1"
    fi

    P_GW_OUT=$(do_ping "$IP_GW")
    GW_LOSS=$(get_loss "$P_GW_OUT")
    [ "$GW_LOSS" -eq 100 ] && GW_PING=999 || GW_PING=$(get_avg "$P_GW_OUT")

    TMP_TSV="/tmp/gecikme_probe_tsv_$$"
    TMP_TARGETS="/tmp/gecikme_probe_targets_$$"
    : > "$TMP_TSV"
    # Duzeltme 4: Hedef listesini maksimum 100 satirla sinirla
    printf '%s\n' "$TARGETS_RAW" | head -n 100 > "$TMP_TARGETS"
    INTERNET_OK="0"

    while IFS='=' read -r T_NAME T_IP; do
        T_NAME=$(printf '%s' "$T_NAME" | sed 's/^[[:space:]]*//;s/[[:space:]]*$//' | tr -d '\t\r\n|')
        T_IP=$(printf '%s' "$T_IP" | tr -d ' \t\r\n')
        [ -z "$T_NAME" ] || [ -z "$T_IP" ] && continue

        if ! validate_target "$T_IP"; then
            continue
        fi

        P_OUT=$(do_ping "$T_IP")
        P_LOSS=$(get_loss "$P_OUT")
        if [ "$P_LOSS" -eq 100 ]; then
            P_AVG=999
        else
            P_AVG=$(get_avg "$P_OUT")
            INTERNET_OK="1"
        fi

        printf "%s\t%s\t%s\t%s\n" "$T_NAME" "$T_IP" "$P_AVG" "$P_LOSS" >> "$TMP_TSV"
    done < "$TMP_TARGETS"

    rm -f "$TMP_TARGETS" 2>/dev/null
    mv -f "$TMP_TSV" "$PROBE_RESULTS" 2>/dev/null
    T_COUNT=$(wc -l < "$PROBE_RESULTS" 2>/dev/null | tr -d ' ')
    REPORT_PAYLOAD=$(tr '\t' '|' < "$PROBE_RESULTS" 2>/dev/null)

    collect_line_telemetry
    # Panel icin son ozet (yalniz yerel, RAM)
    {
        printf 'wan_ip=%s\n' "$TEL_WAN_IP"
        printf 'pppoe_connected=%s\n' "$TEL_PPPOE_CONN"
        printf 'pppoe_uptime=%s\n' "$TEL_PPPOE_UPTIME"
        printf 'pppoe_session_id=%s\n' "$TEL_PPPOE_SID"
        printf 'pppoe_remote=%s\n' "$TEL_PPPOE_REMOTE"
        printf 'wan_link=%s\n' "$TEL_WAN_LINK"
        printf 'wan_speed=%s\n' "$TEL_WAN_SPEED"
        printf 'updated=%s\n' "$(date '+%H:%M:%S')"
    } > /tmp/gecikme_telemetry.kv.$$ 2>/dev/null && mv -f /tmp/gecikme_telemetry.kv.$$ /tmp/gecikme_telemetry.kv

    USER_NAME="Uye"
    CITY_NAME="Bilinmiyor"
    CGNAT="Aktif"
    if [ -f "$META_FILE" ] && command -v jsonfilter >/dev/null 2>&1; then
        U_TMP=$(jsonfilter -i "$META_FILE" -e '@.user' 2>/dev/null)
        C_TMP=$(jsonfilter -i "$META_FILE" -e '@.city' 2>/dev/null)
        CG_TMP=$(jsonfilter -i "$META_FILE" -e '@.cgnat' 2>/dev/null)
        [ -n "$U_TMP" ] && USER_NAME="$U_TMP"
        [ -n "$C_TMP" ] && CITY_NAME="$C_TMP"
        [ -n "$CG_TMP" ] && CGNAT="$CG_TMP"
    fi
    if [ -n "$TEL_WAN_IP" ]; then
        if is_cgnat_ip "$TEL_WAN_IP"; then
            CGNAT="CGNAT Havuzu ($TEL_WAN_IP)"
        elif is_private_ip "$TEL_WAN_IP"; then
            CGNAT="Çift NAT / Modem Arkası ($TEL_WAN_IP)"
        fi
    fi
SCRIPT_HASH=$(sha256sum /usr/bin/gecikme_probe.sh 2>/dev/null | awk '{print $1}')
    RESP=$("$CURL" -fsS --connect-timeout 5 --max-time 20 --max-filesize 65536 -X POST \
        -H "X-Gecikme-App: Harita2026Secure" \
        --data-urlencode "act=report" \
        --data-urlencode "auth_token=$TOKEN" \
        --data-urlencode "script_hash=$SCRIPT_HASH" \
        --data-urlencode "version=$LOCAL_VERSION" \
        --data-urlencode "device_id=$CIHAZ_ID" \
        --data-urlencode "user=$USER_NAME" \
        --data-urlencode "city=$CITY_NAME" \
        --data-urlencode "model=$MODEL" \
        --data-urlencode "uptime=$UPTIME" \
        --data-urlencode "gw_ping=$GW_PING" \
        --data-urlencode "cgnat=$CGNAT" \
        --data-urlencode "wan_ip=$TEL_WAN_IP" \
        --data-urlencode "pppoe_connected=$TEL_PPPOE_CONN" \
        --data-urlencode "pppoe_uptime=$TEL_PPPOE_UPTIME" \
        --data-urlencode "pppoe_session_id=$TEL_PPPOE_SID" \
        --data-urlencode "pppoe_remote=$TEL_PPPOE_REMOTE" \
        --data-urlencode "wan_link=$TEL_WAN_LINK" \
        --data-urlencode "wan_speed=$TEL_WAN_SPEED" \
        --data-urlencode "internet_ok=$INTERNET_OK" \
        --data-urlencode "results=$REPORT_PAYLOAD" \
        "$PROBE_API" 2>/dev/null | tr -d '\r')

    NOW_HB=$(date '+%H:%M:%S')
    if printf '%s\n' "$RESP" | grep -q "^OK|"; then
        write_probe_state "true" "$NOW_HB" "${T_COUNT:-0}"
    else
        write_probe_state "false" "Gonderim Hatasi ($NOW_HB)" "${T_COUNT:-0}"
    fi

    sleep "$INTERVAL"
done
