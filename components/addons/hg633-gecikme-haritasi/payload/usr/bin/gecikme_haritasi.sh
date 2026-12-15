#!/bin/sh
# HG633 add-on: TLS istemcisi /usr/libexec/gecikme-haritasi/curl (HG633 kaynak agacindan curl 8.23.0)
CURL=/usr/libexec/gecikme-haritasi/curl

# Gecikme Haritasi Tam Analiz Araci - OpenWrt v3.2.0 Pro

LOCAL_VERSION="3.2.0"
SCRIPT_PATH="/usr/bin/gecikme_haritasi.sh"
if command -v readlink >/dev/null 2>&1; then
    RP=$(readlink -f "$0" 2>/dev/null)
    [ -n "$RP" ] && SCRIPT_PATH="$RP"
fi

LOCK_DIR="/tmp/gecikme_test.lock.d"
LOCK_FILE="/tmp/gecikme_test.lock"
WORK_DIR="/tmp/gecikme_haritasi_$$"

TOKEN_DOSYASI="/etc/config/gecikme_haritasi_token"
META_FILE="/etc/config/gecikme_haritasi_meta.json"
CRON_PREF="/etc/config/gecikme_haritasi_cron"
PROBE_PREF="/etc/config/gecikme_haritasi_probe"
RESULTS_FILE="/tmp/gecikme_results.tsv"
WEBUI_LOG="/tmp/gecikme_webui.log"

IL_KONTROL_API="https://gecikmeharitasi.net/admin/il_kontrol.php"
SUNUCU_API="https://gecikmeharitasi.net/admin/sunucular.php"
SITE_API="https://gecikmeharitasi.net/admin/test_kaydet.php"

PING_COUNT=4
PING_TIMEOUT=8
TRACE_MAX_HOPS=15
TRACE_WAIT=2

PING_LOG="$WORK_DIR/ping.txt"
TRACERT_LOG="$WORK_DIR/tracert.txt"
SONUC_LOG="$WORK_DIR/sonuc.txt"
SERVER_RAW="$WORK_DIR/servers_raw.txt"
SERVER_FILE="$WORK_DIR/servers.txt"

json_escape() {
    printf '%s' "$1" | sed -e 's/\\/\\\\/g' -e 's/"/\\"/g' | tr -d '\r\n\t'
}

validate_target() {
    case "$1" in
        *[!A-Za-z0-9._:-]*|"") return 1 ;;
        -*) return 1 ;;
        *) return 0 ;;
    esac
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

write_meta_json() {
    U_ESC=$(json_escape "$1")
    C_ESC=$(json_escape "$2")
    CG_ESC=$(json_escape "$3")
    LR_ESC=$(json_escape "$4")
    GW_ESC=$(json_escape "$5")
    GWL_ESC=$(json_escape "${6:-İlk Hop (Gateway) Ping}")
    GWI_ESC=$(json_escape "${7:--}")
    TMP_META="/tmp/gecikme_meta_$$.json"
    umask 077
    cat << METAEOL > "$TMP_META"
{"user":"$U_ESC","city":"$C_ESC","cgnat":"$CG_ESC","last_run":"$LR_ESC","gw_ping":"$GW_ESC","gw_label":"$GWL_ESC","gw_ip":"$GWI_ESC","version":"$LOCAL_VERSION"}
METAEOL
    mv -f "$TMP_META" "$META_FILE" 2>/dev/null
    chmod 600 "$META_FILE" 2>/dev/null
}

# ================================
# TEK TIKLA KALDIRMA (--uninstall)
# ================================
if [ "$1" = "--uninstall" ]; then
    echo "[*] Gecikme Haritasi ve Probe servisi sistemden kaldiriliyor..."
    UNINSTALL_ERR=0

    if [ -f /usr/share/hg633-addons/hg633-gecikme-haritasi/stop ]; then
        /bin/sh /usr/share/hg633-addons/hg633-gecikme-haritasi/stop >/dev/null 2>&1
    fi

    if [ -f "$LOCK_FILE" ] && [ ! -L "$LOCK_FILE" ]; then
        TEST_PID=$(cat "$LOCK_FILE" 2>/dev/null | tr -d ' \t\r\n')

        case "$TEST_PID" in
            ''|*[!0-9]*|0|1) TEST_PID="" ;;
        esac

        if [ -n "$TEST_PID" ] && [ -r "/proc/$TEST_PID/cmdline" ]; then
            TEST_CMD=$(tr '\000' ' ' < "/proc/$TEST_PID/cmdline" 2>/dev/null)

            case "$TEST_CMD" in
                *"/usr/bin/gecikme_haritasi.sh"*)
                    pkill -TERM -P "$TEST_PID" 2>/dev/null
                    kill -TERM "$TEST_PID" 2>/dev/null
                    ;;
            esac
        fi
    fi

    if [ -f /etc/crontabs/root ]; then
        grep -v "/usr/bin/gecikme_haritasi.sh" /etc/crontabs/root > /tmp/gecikme_cron_clean.$$ 2>/dev/null
        if mv -f /tmp/gecikme_cron_clean.$$ /etc/crontabs/root 2>/dev/null; then
            [ -x /etc/init.d/cron ] && PATH=/usr/sbin:/usr/bin:/sbin:/bin /etc/init.d/cron restart >/dev/null 2>&1
        else
            rm -f /tmp/gecikme_cron_clean.$$ 2>/dev/null
            UNINSTALL_ERR=1
        fi
    fi

    # HG633: program dosyalarini paket yoneticisi kaldirir; burada yalnizca
    # ayar ve gecici dosyalar temizlenir.
    rm -f \
          /tmp/gecikme_probe.pid \
          /tmp/gecikme_probe_remote.pid \
          /tmp/gecikme_probe.lock \
          /tmp/gecikme_probe_status.json \
          /tmp/gecikme_probe_results.tsv \
          /tmp/gecikme_telemetry.kv \
          /tmp/gecikme_pppoe_cache \
          /etc/config/gecikme_haritasi_token \
          /etc/config/gecikme_haritasi_meta.json \
          /etc/config/gecikme_haritasi_cron \
          /etc/config/gecikme_haritasi_probe \
          /etc/config/gecikme_haritasi_device_id \
          /tmp/gecikme_webui.log \
          /tmp/gecikme_update.log \
          /tmp/gecikme_update.exit \
          /tmp/gecikme_uploaded_update.sh \
          /tmp/gecikme_test.lock \
          /tmp/gecikme_results.tsv 2>/dev/null || UNINSTALL_ERR=1

    rm -rf /tmp/gecikme_test.lock.d \
           /tmp/gecikme_probe.lock.d \
           /tmp/gecikme_update.lock 2>/dev/null || UNINSTALL_ERR=1

    for d in /tmp/gecikme_haritasi_*; do
        [ -e "$d" ] && rm -rf "$d" 2>/dev/null
    done

    rm -f /tmp/luci-indexcache* 2>/dev/null
    rm -rf /tmp/luci-modulecache 2>/dev/null

    lua -e "require('luci.model.hg633opkg').remove('hg633-gecikme-haritasi')" >/dev/null 2>&1 || UNINSTALL_ERR=1

    if [ "$UNINSTALL_ERR" -ne 0 ]; then
        echo "[!] Kaldirma islemi sirasinda bazi hatalar olustu."
        exit 1
    fi

    echo "[+] Kaldirma islemi basariyla tamamlandi!"
    exit 0
fi

IS_INTERACTIVE=0
if [ -t 0 ]; then
    IS_INTERACTIVE=1
fi

cleanup() {
    rm -rf -- "$WORK_DIR" 2>/dev/null
    rm -f -- "$LOCK_FILE" 2>/dev/null
    rmdir "$LOCK_DIR" 2>/dev/null
    if [ -f "$WEBUI_LOG" ] && [ ! -L "$WEBUI_LOG" ]; then
        tail -n 250 "$WEBUI_LOG" > "${WEBUI_LOG}.tmp" 2>/dev/null && mv -f "${WEBUI_LOG}.tmp" "$WEBUI_LOG" 2>/dev/null
    fi
}

if [ -d "/tmp/gecikme_update.lock" ]; then
    echo "[!] Güncelleme devam ediyor. Analiz başlatılmadı."
    exit 0
fi
if [ -L "$LOCK_DIR" ] || [ -L "$LOCK_FILE" ]; then
    rm -rf "$LOCK_DIR" "$LOCK_FILE" 2>/dev/null
fi

if ! mkdir "$LOCK_DIR" 2>/dev/null; then
    OLD_PID=$(cat "$LOCK_FILE" 2>/dev/null | tr -d ' \t\r\n')
    if [ -n "$OLD_PID" ] && kill -0 "$OLD_PID" 2>/dev/null; then
        echo "[!] Script zaten calisiyor (PID: $OLD_PID), cikiliyor."
        exit 1
    else
        echo "[*] Eski yarim kalmis kilit dosyasi temizlendi."
        rm -rf "$LOCK_DIR" "$LOCK_FILE" 2>/dev/null
        if ! mkdir "$LOCK_DIR" 2>/dev/null; then
            echo "[!] Kilit olusturulamadi, cikiliyor."
            exit 1
        fi
    fi
fi

umask 077
echo "$$" > "$LOCK_FILE"

if [ -d "/tmp/gecikme_update.lock" ]; then
    rm -f "$LOCK_FILE"
    rmdir "$LOCK_DIR" 2>/dev/null
    echo "[!] Güncelleme başladı. Analiz iptal edildi."
    exit 0
fi

trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

mkdir -p "$WORK_DIR" || {
    echo "[X] Gecici dizin olusturulamadi"
    exit 1
}

# ================================
# TOKEN OKUMA VE GIRIS
# ================================
if [ ! -f "$TOKEN_DOSYASI" ]; then
    if [ "$IS_INTERACTIVE" -eq 0 ]; then
        echo "[X] API Token dosyasi bulunamadi! Lutfen LuCI panelinden API kodunuzu kaydedin."
        exit 1
    fi

    echo "[*] Lutfen profilinizdeki API Kodunu girin:"
    printf "Kodunuz: "
    read -r USER_TOKEN
    USER_TOKEN=$(printf '%s' "$USER_TOKEN" | tr -cd 'A-Za-z0-9._-')

    if [ -z "$USER_TOKEN" ]; then
        echo "[X] API kodu bos veya gecersiz formatta olamaz"
        exit 1
    fi

    umask 077
    printf '%s' "$USER_TOKEN" > "$TOKEN_DOSYASI"
    chmod 600 "$TOKEN_DOSYASI" 2>/dev/null
else
    USER_TOKEN=$(cat "$TOKEN_DOSYASI" 2>/dev/null | tr -cd 'A-Za-z0-9._-')
fi

if [ -z "$USER_TOKEN" ]; then
    rm -f "$TOKEN_DOSYASI"
    echo "[X] API kodu bulunamadi! Lutfen LuCI panelinden API kodunuzu kaydedin."
    exit 1
fi

# ================================
# TOKEN DOGRULAMA
# ================================
echo "[*] Kullanici dogrulaniyor..."

API_RESP=$("$CURL" -fsS --connect-timeout 5 --max-time 20 --max-filesize 65536 \
    -X POST \
    --data-urlencode "auth_token=$USER_TOKEN" \
    "$IL_KONTROL_API" 2>/dev/null | tr -d '\r')

if ! printf '%s\n' "$API_RESP" | grep -q "^OK|"; then
    echo "[X] Token hatali, silinmis veya sunucuya ulasilamadi"
    if printf '%s\n' "$API_RESP" | grep -q "^ERR"; then
        rm -f "$TOKEN_DOSYASI"
    fi
    exit 1
fi

API_USER=$(printf '%s\n' "$API_RESP" | cut -d'|' -f2 | tr -d '\n')
API_CITY=$(printf '%s\n' "$API_RESP" | cut -d'|' -f3 | tr -d '\n')

# ================================
# CGNAT TESPITI (WAN IP vs PUBLIC IP)
# ================================
CGNAT_STATUS="Bilinmiyor"
WAN_IP=""
if command -v ifstatus >/dev/null 2>&1 && command -v jsonfilter >/dev/null 2>&1; then
    for iface in wan wan_4 pppoe-wan wwan modem lan; do
        WIP=$(ifstatus "$iface" 2>/dev/null | jsonfilter -e '@["ipv4-address"][0].address' 2>/dev/null)
        if [ -n "$WIP" ] && [ "$iface" != "lan" ]; then
            WAN_IP="$WIP"
            break
        fi
    done
fi

if [ -z "$WAN_IP" ]; then
    WAN_IP=$(ifconfig pppoe-wan 2>/dev/null | sed -n 's/.*inet addr:\([0-9.]*\).*/\1/p' | head -n 1)
fi

PUB_IP=$("$CURL" -fsS --connect-timeout 4 --max-time 6 --max-filesize 1024 https://api.ipify.org 2>/dev/null | tr -cd '0-9.')

if [ -n "$WAN_IP" ] && [ -n "$PUB_IP" ]; then
    if [ "$WAN_IP" = "$PUB_IP" ]; then
        CGNAT_STATUS="Açık / Statik ($PUB_IP)"
    elif is_cgnat_ip "$WAN_IP"; then
        CGNAT_STATUS="CGNAT Havuzu ($WAN_IP)"
    elif is_private_ip "$WAN_IP"; then
        CGNAT_STATUS="Çift NAT / Modem Arkası ($WAN_IP)"
    else
        CGNAT_STATUS="CGNAT / Farklı IP ($WAN_IP)"
    fi
elif [ -n "$PUB_IP" ]; then
    CGNAT_STATUS="Dış IP: $PUB_IP"
fi

if [ "$IS_INTERACTIVE" -eq 1 ]; then
    while true; do
        echo ""
        echo "==========================================="
        echo "   Hos Geldin, $API_USER"
        echo "   Sistemde Kayitli Iliniz: $API_CITY"
        echo "   Baglanti Durumu: $CGNAT_STATUS"
        echo "==========================================="
        echo "[1] Ilim Dogru, Teste Basla"
        echo "[2] Ilim Yanlis, Profilimden Degistirecegim (Cikis)"
        echo "[3] Farkli Bir API Kodu Girecegim"
        echo ""

        printf "Seciminiz (1/2/3): "
        if ! read -r CONFIRM; then
            exit 1
        fi

        case "$CONFIRM" in
            1) break ;;
            2) exit 0 ;;
            3)
                rm -f "$TOKEN_DOSYASI"
                rm -rf "$WORK_DIR" "$LOCK_DIR" "$LOCK_FILE" 2>/dev/null
                trap - EXIT INT TERM
                exec "$SCRIPT_PATH"
                ;;
            *) echo "[X] Hatali secim yaptiniz." ;;
        esac
    done
else
    echo "[*] Kullanici: $API_USER | Kayitli Il: $API_CITY | IP: $CGNAT_STATUS"
    echo "[*] Test baslatiliyor..."
fi

echo ""
echo "[*] Sunucu listesi aliniyor..."

if ! "$CURL" -fsS --connect-timeout 5 --max-time 20 --max-filesize 65536 "$SUNUCU_API" 2>/dev/null | tr -d '\r' > "$SERVER_RAW"; then
    echo "[X] Sunucu listesi alinamadi"
    exit 1
fi

if grep -q "^BAKIM_MODU=AKTIF" "$SERVER_RAW"; then
    echo "[!] Sistem su anda bakim modundadir."
    exit 0
fi

awk -F '=' '
    NF >= 2 {
        key=$1
        val=$2
        sub(/^[[:space:]]+/, "", key)
        sub(/[[:space:]]+$/, "", key)
        sub(/^[[:space:]]+/, "", val)
        sub(/[[:space:]].*$/, "", val)
        if (key != "" && val != "" && key != "BAKIM_MODU")
            print key "=" val
    }
' "$SERVER_RAW" | head -n 100 > "$SERVER_FILE"

S_COUNT=$(wc -l < "$SERVER_FILE" | tr -d ' ')

if [ "${S_COUNT:-0}" -eq 0 ]; then
    echo "[X] Hic sunucu bulunamadi"
    exit 1
fi

echo "[+] $S_COUNT adet sunucu tespit edildi."

PING_HAS_4=0
if ping -4 -c 1 -W 1 127.0.0.1 >/dev/null 2>&1; then
    PING_HAS_4=1
fi

get_packet_loss() {
    FILE="$1"
    LOSS=$(sed -nr 's/.* ([0-9]+([.][0-9]+)?)% packet loss.*/\1/p' "$FILE" | tail -n 1)
    [ -z "$LOSS" ] && LOSS="100"
    awk -v l="$LOSS" 'BEGIN { printf "%.0f", l + 0 }'
}

get_ping_avg() {
    FILE="$1"
    AVG=$(sed -nr 's#.*= *[0-9.]+/([0-9.]+)/[0-9.]+.*#\1#p' "$FILE" | tail -n 1)
    [ -z "$AVG" ] && AVG="999"
    awk -v v="$AVG" 'BEGIN {
        val = v + 0
        if (val <= 0) val = 1
        printf "%.0f", val
    }'
}

run_ping() {
    TARGET="$1"
    if ! validate_target "$TARGET"; then
        : > "$PING_LOG"
        return 1
    fi
    if [ "$PING_HAS_4" -eq 1 ]; then
        ping -4 -c "$PING_COUNT" -W "$PING_TIMEOUT" "$TARGET" > "$PING_LOG" 2>/dev/null
    else
        ping -c "$PING_COUNT" -W "$PING_TIMEOUT" "$TARGET" > "$PING_LOG" 2>/dev/null
    fi
}

# ================================
# AKILLI ILK HOP (MODEM vs ISS GATEWAY) TESPITI
# ================================
resolve_first_hop() {
    DEF_ROUTE="default via $(ifconfig pppoe-wan 2>/dev/null | sed -n 's/.*P-t-P:\([0-9.]*\).*/\1/p' | head -n 1) dev pppoe-wan" # HG633-ILKHOP
    GW_CAND=$(printf '%s\n' "$DEF_ROUTE" | awk '/via/ {for(i=1;i<=NF;i++) if($i=="via") {print $(i+1); exit}}')
    DEV_CAND=$(printf '%s\n' "$DEF_ROUTE" | awk '/dev/ {for(i=1;i<=NF;i++) if($i=="dev") {print $(i+1); exit}}')

    if [ -z "$GW_CAND" ] && [ -n "$DEV_CAND" ]; then
        # HG633: no iproute2; the PPP peer comes from ifconfig.
        GW_CAND=$(ifconfig "$DEV_CAND" 2>/dev/null | sed -n 's/.*P-t-P:\([0-9.]*\).*/\1/p' | head -n 1)
    fi

    if [ -z "$GW_CAND" ] || ! validate_target "$GW_CAND"; then
        TTL_OUT=$(ping -c 1 -W 2 -t 1 1.1.1.1 2>/dev/null || busybox ping -c 1 -W 2 -t 1 1.1.1.1 2>/dev/null)
        GW_CAND=$(printf '%s\n' "$TTL_OUT" | sed -nr 's/.*[Ff]rom ([0-9]+\.[0-9]+\.[0-9]+\.[0-9]+).*/\1/p' | head -n 1)
    fi

    if [ -z "$GW_CAND" ] || ! validate_target "$GW_CAND"; then
        GW_CAND="192.168.1.1"
    fi

    IP_GW="$GW_CAND"

    case "$DEV_CAND" in
        pppoe*|ppp*|ptm*|nas*|wwan*)
            GW_LABEL="İSS İlk Hop (BNG/PoP)"
            ;;
        *)
            if is_private_ip "$IP_GW"; then
                GW_LABEL="Yerel Modem / Gateway"
            elif is_cgnat_ip "$IP_GW"; then
                GW_LABEL="İSS CGNAT Gateway"
            else
                GW_LABEL="İSS İlk Hop (Gateway)"
            fi
            ;;
    esac
}

resolve_first_hop

echo "[-] $GW_LABEL test ediliyor ($IP_GW)"
run_ping "$IP_GW"

LOSS_GW=$(get_packet_loss "$PING_LOG")
if [ "$LOSS_GW" -eq 100 ]; then
    TTL_FALLBACK=$(ping -c 2 -W 2 -t 1 8.8.8.8 2>/dev/null | sed -nr 's/.*time=([0-9.]+).*/\1/p' | head -n 1)
    if [ -n "$TTL_FALLBACK" ]; then
        PING_GW=$(awk -v v="$TTL_FALLBACK" 'BEGIN { val=v+0; if(val<=0) val=1; printf "%.0f", val }')
        LOSS_GW="0"
    else
        PING_GW="999"
    fi
else
    PING_GW=$(get_ping_avg "$PING_LOG")
fi

echo "Sonuc: ${PING_GW}ms | Paket Kaybi: %${LOSS_GW}"

NOW_DATE=$(date '+%d.%m.%Y %H:%M:%S')
if [ "$PING_GW" = "999" ]; then
    GW_SUMMARY="ICMP Yanıtı Yok ($IP_GW)"
else
    GW_SUMMARY="${PING_GW} ms (%${LOSS_GW} Kayıp)"
fi
write_meta_json "$API_USER" "$API_CITY" "$CGNAT_STATUS" "$NOW_DATE" "$GW_SUMMARY" "$GW_LABEL" "$IP_GW"

TMP_RES="$WORK_DIR/results.tsv"
: > "$TMP_RES"
printf "%s\t%s\t%s\t%s\n" "$GW_LABEL" "$IP_GW" "$PING_GW" "$LOSS_GW" >> "$TMP_RES"

SCRIPT_HASH=""
if command -v sha256sum >/dev/null 2>&1; then
    SCRIPT_HASH=$(sha256sum "$SCRIPT_PATH" 2>/dev/null | awk '{print $1}')
elif command -v sha256 >/dev/null 2>&1; then
    SCRIPT_HASH=$(sha256 "$SCRIPT_PATH" 2>/dev/null | awk '{print $1}')
fi

POST_DATA="auth_token=$USER_TOKEN"
POST_DATA="${POST_DATA}&ping_gateway=$PING_GW"
POST_DATA="${POST_DATA}&loss_gateway=$LOSS_GW"
POST_DATA="${POST_DATA}&script_hash=$SCRIPT_HASH"
POST_DATA="${POST_DATA}&version=$LOCAL_VERSION"

: > "$TRACERT_LOG"

TRACE_MODE=""
if command -v mtr >/dev/null 2>&1; then
    TRACE_MODE="mtr"
elif command -v traceroute >/dev/null 2>&1 && traceroute -I -n -m 1 -w 1 -q 1 127.0.0.1 >/dev/null 2>&1; then
    TRACE_MODE="traceroute-icmp"
elif command -v busybox >/dev/null 2>&1 && busybox traceroute -I -n -m 1 -w 1 -q 1 127.0.0.1 >/dev/null 2>&1; then
    TRACE_MODE="busybox-traceroute-icmp"
elif command -v traceroute >/dev/null 2>&1; then
    TRACE_MODE="traceroute"
elif command -v busybox >/dev/null 2>&1 && \
     busybox --list 2>/dev/null | grep -qx "traceroute"; then
    TRACE_MODE="busybox-traceroute"
elif command -v tracepath >/dev/null 2>&1; then
    TRACE_MODE="tracepath"
fi

run_mtr_trace() {
    M_TARGET="$1"
    M_OUT=$(mtr -r -c 1 -n -m "$TRACE_MAX_HOPS" "$M_TARGET" 2>/dev/null)
    if printf '%s\n' "$M_OUT" | grep -qE '^[[:space:]]*[0-9]+\.\|--'; then
        printf '%s\n' "$M_OUT" | awk -v target="$M_TARGET" -v max_hops="$TRACE_MAX_HOPS" '
            BEGIN {
                printf "traceroute to %s (%s), %s hops max, ICMP mode\n", target, target, max_hops
            }
            /^[[:space:]]*[0-9]+\.\|--/ {
                hop = $1
                sub(/\.\|--.*/, "", hop)
                ip = $2
                ms = $5
                if (ip == "???" || ip == "")
                    printf " %2d  *\n", hop
                else
                    printf " %2d  %s (%s)  %s ms\n", hop, ip, ip, ms
            }
        '
        return 0
    fi
    return 1
}

IDX=0
while IFS='=' read -r KEY VAL; do
    KEY=$(printf '%s' "$KEY" | tr -d '\r')
    VAL=$(printf '%s' "$VAL" | tr -d '\r' | awk '{print $1}')

    [ -z "$KEY" ] && continue
    [ -z "$VAL" ] && continue

    if ! validate_target "$VAL"; then
        echo "[!] Gecersiz hedef formati atlandi: $VAL"
        continue
    fi

    IDX=$((IDX + 1))
    CLEAN_NAME=$(printf '%s' "$KEY" | sed 's/_IP$//' | tr -d '\t\r\n')
    SAFE_NAME=$(printf '%s' "$CLEAN_NAME" | sed 's/[^A-Za-z0-9_]/_/g; s/__*/_/g; s/^_//; s/_$//')
    [ -z "$SAFE_NAME" ] && SAFE_NAME="server_${IDX}"

    echo "[-] ($IDX/$S_COUNT) $CLEAN_NAME test ediliyor ($VAL)"

    run_ping "$VAL"

    LOSS_VAL=$(get_packet_loss "$PING_LOG")
    if [ "$LOSS_VAL" -eq 100 ]; then
        PING_VAL="999"
    else
        PING_VAL=$(get_ping_avg "$PING_LOG")
    fi

    echo "Sonuc: ${PING_VAL}ms | Paket Kaybi: %${LOSS_VAL}"

    printf "%s\t%s\t%s\t%s\n" "$CLEAN_NAME" "$VAL" "$PING_VAL" "$LOSS_VAL" >> "$TMP_RES"
    cp -f "$TMP_RES" "$RESULTS_FILE" 2>/dev/null

if [ -n "$TRACE_MODE" ]; then
        echo "      Rota izleniyor..."
        echo "=== $CLEAN_NAME [$VAL] ($GW_LABEL: $IP_GW) ===" >> "$TRACERT_LOG"

        case "$TRACE_MODE" in
            mtr)
                if ! run_mtr_trace "$VAL" >> "$TRACERT_LOG" 2>/dev/null; then
                    traceroute -I -n -m "$TRACE_MAX_HOPS" -w "$TRACE_WAIT" -q 1 "$VAL" >> "$TRACERT_LOG" 2>/dev/null || \
                    busybox traceroute -n -m "$TRACE_MAX_HOPS" -w "$TRACE_WAIT" -q 1 "$VAL" >> "$TRACERT_LOG" 2>/dev/null
                fi
                ;;
            traceroute-icmp)
                traceroute -I -n -m "$TRACE_MAX_HOPS" -w "$TRACE_WAIT" -q 1 "$VAL" >> "$TRACERT_LOG" 2>/dev/null
                ;;
            busybox-traceroute-icmp)
                busybox traceroute -I -n -m "$TRACE_MAX_HOPS" -w "$TRACE_WAIT" -q 1 "$VAL" >> "$TRACERT_LOG" 2>/dev/null
                ;;
            traceroute)
                traceroute -n -m "$TRACE_MAX_HOPS" -w "$TRACE_WAIT" -q 1 "$VAL" >> "$TRACERT_LOG" 2>/dev/null
                ;;
            tracepath)
                tracepath -n -m "$TRACE_MAX_HOPS" "$VAL" >> "$TRACERT_LOG" 2>/dev/null
                ;;
            busybox-traceroute)
                busybox traceroute -n -m "$TRACE_MAX_HOPS" -w "$TRACE_WAIT" -q 1 "$VAL" >> "$TRACERT_LOG" 2>/dev/null
                ;;
        esac
        echo "" >> "$TRACERT_LOG"
    fi
    POST_DATA="${POST_DATA}&ping_${SAFE_NAME}=${PING_VAL}"
    POST_DATA="${POST_DATA}&loss_${SAFE_NAME}=${LOSS_VAL}"

done < "$SERVER_FILE"

mv -f "$TMP_RES" "$RESULTS_FILE" 2>/dev/null

echo ""
echo "[*] Veriler ve rota kayitlari gonderiliyor..."

if [ -s "$TRACERT_LOG" ]; then
    "$CURL" -fsS --connect-timeout 10 --max-time 30 --max-filesize 65536 \
        -X POST \
        -H "X-Gecikme-App: Harita2026Secure" \
        --data "$POST_DATA" \
        --data-urlencode "tracert_data@$TRACERT_LOG" \
        "$SITE_API" > "$SONUC_LOG" 2>/dev/null
else
    "$CURL" -fsS --connect-timeout 10 --max-time 30 --max-filesize 65536 \
        -X POST \
        -H "X-Gecikme-App: Harita2026Secure" \
        --data "$POST_DATA" \
        "$SITE_API" > "$SONUC_LOG" 2>/dev/null
fi

if [ -s "$SONUC_LOG" ]; then
    cat "$SONUC_LOG"
else
    echo "[-] Sunucuya veri gonderilemedi"
fi

NOW_DATE=$(date '+%d.%m.%Y %H:%M:%S')
write_meta_json "$API_USER" "$API_CITY" "$CGNAT_STATUS" "$NOW_DATE" "$GW_SUMMARY" "$GW_LABEL" "$IP_GW"

echo ""
echo "[+] Islem tamamlandi"

exit 0
