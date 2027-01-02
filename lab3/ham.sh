#!/bin/bash
# Các hàm chạy trên máy macOS, dùng chung cho mọi lệnh thử. $OUT = nơi để kết quả của lệnh đang chạy.
SDK=$(xcrun --sdk iphonesimulator --show-sdk-path); A="$(uname -m)-apple-ios15.0-simulator"; LIB=/tmp/lib; mkdir -p "$LIB"
printf '%s' '{"aps":{"alert":{"title":"Thử thông báo","body":"Dòng này để kiểm tra danh sách thông báo."},"sound":"default"}}' > /tmp/push.apns

dich() { # biên dịch mọi bản tweak và app nhạc
  local f n app=/tmp/Nhac.app
  for f in lab3/Tweak*Sim.m; do n=$(basename "$f" .m)
    ( clang -target "$A" -isysroot "$SDK" -fobjc-arc -dynamiclib -Wno-everything -DAOD_VERSION="\"$n $(cat lab3/phienban 2>/dev/null)\"" -framework UIKit -framework Foundation -framework QuartzCore -framework CoreGraphics -framework CoreMotion -framework Accelerate \
        "$f" lab3/support.m lab3/BackBoardServices.tbd -o "$LIB/$n.dylib" && codesign -f -s - "$LIB/$n.dylib" && echo "đã biên dịch $n" ) & done; wait
  rm -rf "$app"; mkdir -p "$app"; cp lab3/nhac/Info.plist "$app/"
  clang -target "$A" -isysroot "$SDK" -fobjc-arc -Wno-everything -framework UIKit -framework Foundation -framework AVFoundation -framework MediaPlayer -framework CoreGraphics lab3/nhac/main.m -o "$app/Nhac" && codesign -f -s - "$app" && echo "đã biên dịch app nhạc"; }

tao() { # tao <tên> <kiểu máy> <iOS>: dựng máy giả lập một lần, chạy trước một lượt không có tweak để iOS dựng dữ liệu
  if [ -s "/tmp/may-$1" ]; then UDID=$(cat "/tmp/may-$1"); return 0; fi
  UDID=$(xcrun simctl create "$1" "$2" "com.apple.CoreSimulator.SimRuntime.iOS-${3//./-}") || { echo "!!!! không tạo được $1"; xcrun simctl list runtimes; return 1; }
  echo "=== tạo $1 $UDID"; date; xcrun simctl boot "$UDID"; xcrun simctl bootstatus "$UDID" -b | tail -1; sleep 20
  xcrun simctl install "$UDID" /tmp/Nhac.app && echo "đã cài app nhạc"; sleep 5; xcrun simctl shutdown "$UDID"; sleep 2; echo "$UDID" > "/tmp/may-$1"; date; }

giup() { local dir="$1"; shift; case "$1" in
  push) xcrun simctl push "$UDID" com.apple.MobileSMS /tmp/push.apns;;
  nhac) xcrun simctl launch "$UDID" com.aodx.nhac; sleep 3; cat "$(xcrun simctl get_app_container "$UDID" com.aodx.nhac data)/Documents/nhac.txt"; echo;;
  dungnhac) xcrun simctl terminate "$UDID" com.aodx.nhac;;
  quay) xcrun simctl io "$UDID" recordVideo --codec h264 --force "$dir/video.mp4" > "$dir/rec.txt" 2>&1 & VIDEO=$!; for _ in $(seq 1 160); do grep -q "Recording started" "$dir/rec.txt" && break; sleep 0.25; done; cat "$dir/rec.txt";;
  ngungquay) kill -INT "$VIDEO"; for _ in $(seq 1 40); do kill -0 "$VIDEO" 2>/dev/null || break; sleep 0.25; done; ls -la "$dir/video.mp4";;
  nhatky) xcrun simctl spawn "$UDID" log stream --level debug --style compact --predicate 'process == "SpringBoard" AND subsystem CONTAINS "SpringBoard"' > "$dir/log.txt" 2>&1 & STREAM=$!;;
  ngungnhatky) kill "$STREAM";;
  mv) mv "$dir/video.mp4" "$dir/$(basename "$3")"; cp "$dir/$(basename "$3")" "$OUT/$(basename "$dir" | sed s/^aodx-//)/";;
  *) "$@";;
  esac; }

chay() { # chay <nhãn> <bản tweak> <kịch bản> [BIẾN=giá trị...]
  local nhan="$1" lib="$LIB/$2.dylib" kb="$3" dir="/tmp/aodx-$1" kq="$OUT/$1" q n c e; shift 3; e=()
  [ -e "$lib" ] || { echo "!!!! không có $lib"; return 1; }
  rm -rf "$dir"; mkdir -p "$dir" "$kq"; echo "=== $nhan ($kb $*)"; date; for q in "$@"; do e+=("SIMCTL_CHILD_$q"); done
  env ${e[@]+"${e[@]}"} SIMCTL_CHILD_AODX_DIR="$dir" SIMCTL_CHILD_AODX_KICHBAN="$kb" SIMCTL_CHILD_DYLD_INSERT_LIBRARIES="$lib" xcrun simctl boot "$UDID" || echo "!!!! không khởi động được máy"
  local t=$SECONDS max=${GIOIHAN:-1500}
  while [ $((SECONDS - t)) -lt "$max" ]; do
    [ ! -e "$dir/trace.txt" ] && [ $((SECONDS - t)) -gt 240 ] && { echo "!!!! SpringBoard không chạy với tweak"; break; }
    if [ -e "$dir/ask" ]; then q=$(cat "$dir/ask"); rm -f "$dir/ask"; n=${q%% *}; q=${q#* }; echo "nhờ: $q"; giup "$dir" $q; touch "$dir/tl-$n"; fi
    [ -e "$dir/done" ] && break; sleep 0.25
  done
  echo "xong $nhan sau $((SECONDS - t)) giây"; [ -e "$dir/done" ] || echo "!!!! hết giờ mà chưa xong"
  cp "$dir"/trace.txt "$dir"/nhatky*.txt "$dir"/*.jpg "$kq/" 2>/dev/null; [ -s "$dir/log.txt" ] && tail -c 4000000 "$dir/log.txt" > "$kq/log.txt"
  for c in $(ls -t ~/Library/Logs/DiagnosticReports/*.ips 2>/dev/null | head -4); do echo "báo lỗi: $(basename "$c")"; case "$c" in *SpringBoard*|*backboardd*|*Nhac*) cp "$c" "$kq/";; esac; rm -f "$c"; done
  if [ -s "$dir/video.mp4" ]; then if [ "$(stat -f %z "$dir/video.mp4")" -lt 45000000 ]; then cp "$dir/video.mp4" "$kq/"; else avconvert --preset Preset1280x720 --source "$dir/video.mp4" --output "$kq/video.mp4" 2>&1 | tail -1; fi; fi
  xcrun simctl shutdown "$UDID"; sleep 2; date; }

gui() { # đẩy mọi kết quả đang có lên nhánh ket-qua-* của máy này
  local g=/tmp/gui; rm -rf "$g"; mkdir "$g"; cp -R /tmp/ketqua/. "$g/"; ( cd "$g" && git init -q -b "$NHANH" . && git add -A && git -c user.name=github-actions -c user.email=actions@github.com commit -q -m "Kết quả thử nghiệm $GITHUB_RUN_NUMBER ($(date -u +%H:%M))" \
    && git push -q -f "https://x-access-token:${GITHUB_TOKEN}@github.com/${GITHUB_REPOSITORY}.git" "$NHANH" && echo "đã gửi lên $NHANH $(date -u +%H:%M:%S)" ); }
nho_heap() { local p; p=$(pgrep -f "RuntimeRoot/System/Library/CoreServices/SpringBoard.app/SpringBoard" | head -1); local d; d=$(ls -dt /tmp/aodx-* | head -1); { echo "### $1 pid $p"; heap "$p" 2>/dev/null | grep -E "AOD|Process|zones|CABasicAnimation|CADisplayLink|NSTimer|All zones" | head -40; leaks "$p" 2>/dev/null | grep -E "leaks for|AOD|ROOT" | head -30; } >> "$d/nhatky-heap.txt" 2>&1; }

# muc <nhãn> <lệnh...>: làm một mục đúng một lần trên mỗi máy, gửi kết quả ngay, rồi nhường cho danh sách mới hơn nếu đã có
muc() { local n="$1"; shift; [ -e "/tmp/xong-$n" ] && return 0; "$@"; touch "/tmp/xong-$n"; gui; git fetch -q --depth 1 origin thu-nghiem; if [ "$(git rev-parse FETCH_HEAD:lab3)" != "$(git rev-parse HEAD:lab3)" ]; then echo "có danh sách mới"; exit 0; fi; }

# Dò phía máy chủ: kiểu của _PMLowPowerMode trên macOS, và SpringBoard của giả lập nhắc tới LowPowerMode ở đâu
domay() { mkdir -p "$OUT/domay"; { clang -fobjc-arc -Wno-everything -framework Foundation lab3/domay.m -o /tmp/domay && /tmp/domay
  local f=/System/Library/PrivateFrameworks/LowPowerMode.framework; ls -la $f
  for r in /Library/Developer/CoreSimulator/Volumes/*/Library/Developer/CoreSimulator/Profiles/Runtimes/*/Contents/Resources/RuntimeRoot; do echo "### $r"; find "$r" -iname "*LowPower*" -maxdepth 8 2>/dev/null | head -20
    for b in System/Library/PrivateFrameworks/SpringBoard.framework/SpringBoard System/Library/CoreServices/SpringBoard.app/SpringBoard System/Library/PrivateFrameworks/CoreDuet.framework/CoreDuet; do [ -e "$r/$b" ] || continue; echo "-- $b"; otool -L "$r/$b" | grep -iE "power|coreduet"; strings -a "$r/$b" | grep -iE "LowPowerMode|PMLowPower|BatterySaver" | head -20; done; done; } > "$OUT/domay/domay.txt" 2>&1; head -60 "$OUT/domay/domay.txt"; }

dichnut() { # bản giả lập của nút Trung tâm điều khiển
  local b=/tmp/nutcc/AODToggle.bundle; mkdir -p "$b"; cp lab3/nut/Info.plist lab3/nut/SettingsIcon*.png "$b/"; /usr/libexec/PlistBuddy -c "Set :CFBundleSupportedPlatforms:0 iPhoneSimulator" "$b/Info.plist"
  clang -target "$A" -isysroot "$SDK" -fobjc-arc -bundle -undefined dynamic_lookup -Wno-everything -Ilab3/nut/include -framework UIKit -framework Foundation -framework CoreGraphics lab3/nut/AODToggle.m -o "$b/AODToggle" && codesign -f -s - "$b" && echo "đã biên dịch nút"; }
