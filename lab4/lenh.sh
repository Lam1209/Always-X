SO=30
. lab3/ham.sh; . lab4/chung.sh; dich
case "$MAY" in ip16) tao ip16 "iPhone X" 16.4;; ip15) tao ip15 "iPhone 8" 15.5;; esac
[ -n "$UDID" ] || exit 0
muc4() { local n="$1"; shift; [ -e "/tmp/xong-$n" ] && return 0; "$@"; touch "/tmp/xong-$n"; gui; git fetch -q --depth 1 origin thu-nghiem; [ "$(git rev-parse FETCH_HEAD:lab4)" = "$(git rev-parse HEAD:lab4)" ] || { echo "có danh sách mới"; exit 0; }; }
GIOIHAN=620; G=AODX_GIALAP=tui,giatoc,pin; N=""; [ "$MAY" = ip15 ] && N=KINH_NHAC=1
[ "$MAY" = ip16 ] && muc4 v8 chay v8 Tweak280Sim vach $G
muc4 r8 chay r8 Tweak280Sim cuoi $G
muc4 t8 chay t8 Tweak280Sim tron $G $N
muc4 f8 chay f8 Tweak280Sim tron $G $N QUAYPHIM=1 CHIPHIM=1
