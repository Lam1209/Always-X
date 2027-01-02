SO=29
. lab3/ham.sh; . lab4/chung.sh; dich
case "$MAY" in ip16) tao ip16 "iPhone X" 16.4;; ip15) tao ip15 "iPhone 8" 15.5;; esac
[ -n "$UDID" ] || exit 0
muc4() { local n="$1"; shift; [ -e "/tmp/xong-$n" ] && return 0; "$@"; touch "/tmp/xong-$n"; gui; git fetch -q --depth 1 origin thu-nghiem; [ "$(git rev-parse FETCH_HEAD:lab4)" = "$(git rev-parse HEAD:lab4)" ] || { echo "có danh sách mới"; exit 0; }; }
GIOIHAN=620; G=AODX_GIALAP=tui,giatoc,pin; N=""; [ "$MAY" = ip15 ] && N=KINH_NHAC=1
[ "$MAY" = ip16 ] && muc4 v7 chay v7 Tweak280Sim vach $G
muc4 f6 chay f6 Tweak280Sim tron $G $N QUAYPHIM=1 CHIPHIM=1
muc4 t6 chay t6 Tweak280Sim tron $G $N
muc4 c6 trangaod c6
muc4 r6 chay r6 Tweak280Sim cuoi $G
