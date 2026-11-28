#!/bin/bash
# 相似对比页下滑的模拟器验收。用法：scripts/verify-similar-compare.sh [app-debug.apk]
# 只连一台设备时直接用它；连着多台时用 ANDROID_SERIAL=<serial> 指定。只在模拟器上跑。
#
# 一条脚本走完：按住时的提示、连滑合成一条撤回、停在 1/1、再滑回到列表且这组消失。
# 截图只留三张，飞出从同一次录屏抽一帧。不 pm clear。四张图已经在媒体库里就不再整库扫描。
# 删进应用垃圾桶之后，下次从垃圾桶移出来再用。
#
# 模拟器上除此四张以外的图片会挪到 /data/local/tmp/cp-verify-stash（不删），
# 避免相似扫描把整库再哈希一遍。要放回去需要自行拷回 DCIM 再扫描。

set -euo pipefail

APK=${1:-}
PKG=com.winters.cleanphotos
OUT=${VERIFY_OUT:-/tmp/cp-verify}
MIN_FREE_KB=348160 # 340MB。模拟器系统盘常只有几 GB；低于约 280MB 时安装会被拒绝。
DIR=/sdcard/DCIM/cleanphotos-verify
STASH=/data/local/tmp/cp-verify-stash
BASE_TAKEN=1763200000000

connected=$(command adb devices | awk 'NR>1 && $2=="device" {print $1}')
SERIAL=${ANDROID_SERIAL:-}
if [[ -z "$SERIAL" ]]; then
  count=$(printf '%s\n' "$connected" | grep -c . || true)
  if [[ "$count" -ne 1 ]]; then
    echo "连着 ${count} 台设备。用 ANDROID_SERIAL=<serial> 指定一台模拟器。" >&2
    exit 1
  fi
  SERIAL=$connected
fi
if ! printf '%s\n' "$connected" | grep -qx "$SERIAL"; then
  echo "没有 ${SERIAL}。" >&2
  exit 1
fi
case "$SERIAL" in
  emulator-*) ;;
  *)
    echo "${SERIAL} 不是模拟器。这条验收会把相册里的其他图片挪走，只在模拟器上跑。" >&2
    exit 1
    ;;
esac

adb() { command adb -s "$SERIAL" "$@"; }

mkdir -p "$OUT/fixtures"
rm -f "$OUT"/0*.png "$OUT/ui.xml" "$OUT/visible.txt"

say() { printf '%s\n' "$*"; }

fail() {
  say "失败：$*"
  if [[ -f "$OUT/ui.xml" ]]; then
    python3 - "$OUT/ui.xml" > "$OUT/visible.txt" << 'PY'
import re, sys
xml = open(sys.argv[1], encoding="utf-8", errors="replace").read()
seen = []
for node in re.findall(r"<node\b[^>]*>", xml):
    for key in ("text", "content-desc"):
        m = re.search(rf'\b{key}="([^"]*)"', node)
        if m and m.group(1):
            seen.append(m.group(1))
print(" | ".join(seen))
PY
    say "界面文字：$(cat "$OUT/visible.txt")"
  fi
  adb shell input motionevent UP 540 1200 >/dev/null 2>&1 || true
  exit 1
}

visible_text() {
  adb shell uiautomator dump /sdcard/cp-verify-ui.xml >/dev/null
  adb shell cat /sdcard/cp-verify-ui.xml > "$OUT/ui.xml"
  python3 - "$OUT/ui.xml" << 'PY'
import re, sys
xml = open(sys.argv[1], encoding="utf-8", errors="replace").read()
seen = []
for node in re.findall(r"<node\b[^>]*>", xml):
    for key in ("text", "content-desc"):
        m = re.search(rf'\b{key}="([^"]*)"', node)
        if m and m.group(1):
            seen.append(m.group(1))
print("\n".join(seen))
PY
}

has_text() {
  local needle=$1
  grep -F -q -- "$needle" "$OUT/visible.txt"
}

require_text() {
  local needle=$1
  has_text "$needle" || fail "界面上没有「$needle」"
}

forbid_text() {
  local needle=$1
  if has_text "$needle"; then
    fail "界面上不该有「$needle」"
  fi
}

snap_text() {
  visible_text > "$OUT/visible.txt"
}

tap_text() {
  local label=$1 where=${2:-any}
  snap_text
  local xy
  if ! xy=$(python3 - "$OUT/ui.xml" "$label" "$where" << 'PY'
import re, sys
xml = open(sys.argv[1], encoding="utf-8", errors="replace").read()
label, where = sys.argv[2], sys.argv[3]
cands = []
for node in re.findall(r"<node\b[^>]*>", xml):
    texts = []
    for key in ("text", "content-desc"):
        m = re.search(rf'\b{key}="([^"]*)"', node)
        if m and m.group(1):
            texts.append(m.group(1))
    if label not in texts and not any(t.startswith(label) for t in texts):
        continue
    b = re.search(r'bounds="\[(\d+),(\d+)\]\[(\d+),(\d+)\]"', node)
    if not b:
        continue
    x1, y1, x2, y2 = map(int, b.groups())
    if x2 <= x1 or y2 <= y1:
        continue
    exact = label in texts
    cands.append((0 if exact else 1, y1, (x1 + x2) // 2, (y1 + y2) // 2, y2))
if not cands:
    sys.exit(1)
if where == "bottom":
    cands = [c for c in cands if c[4] > 2000] or cands
cands.sort()
print(cands[0][2], cands[0][3])
PY
  ); then
    fail "点不到「$label」"
  fi
  adb shell input tap $xy
  sleep 0.6
}

# ---------- 空间、动画、测试图 ----------

avail=$(adb shell df -k /data | awk 'NR==2 {print $4}')
say "可用空间 ${avail}KB"
if [[ "$avail" -lt "$MIN_FREE_KB" ]]; then
  fail "可用空间低于 340MB，安装会被拒绝"
fi

if [[ -n "$APK" ]]; then
  adb install -r "$APK"
fi

for key in animator_duration_scale transition_animation_scale window_animation_scale; do
  scale=$(adb shell settings get global "$key" | tr -d '\r')
  if [[ "$scale" == "0" || "$scale" == "0.0" ]]; then
    adb shell settings put global "$key" 1
    say "把 $key 从 0 调回 1，否则最后一张飞完才会离开的过程看不出来"
  fi
done

python3 - "$OUT/fixtures" << 'PY'
import os, subprocess, sys
font = {
"1": ["00100","01100","00100","00100","00100","00100","01110"],
"2": ["01110","10001","00001","00010","00100","01000","11111"],
"3": ["01110","10001","00001","00110","00001","10001","01110"],
"4": ["00010","00110","01010","10010","11111","00010","00010"],
}
W = H = 360
out = sys.argv[1]
os.makedirs(out, exist_ok=True)

def render(digit, border):
    img = bytearray(W * H * 3)
    for y in range(H):
        for x in range(W):
            luma = 48 + int(140 * x / (W - 1))
            i = (y * W + x) * 3
            img[i:i+3] = bytes((luma, luma, min(255, luma + 6)))
    glyph = font[digit]
    scale = 14
    gw, gh = 5 * scale, 7 * scale
    ox, oy = (W - gw) // 2, (H - gh) // 2 + 10
    for gy, row in enumerate(glyph):
        for gx, ch in enumerate(row):
            if ch != "1":
                continue
            for dy in range(scale):
                for dx in range(scale):
                    x, y = ox + gx * scale + dx, oy + gy * scale + dy
                    i = (y * W + x) * 3
                    img[i:i+3] = b"\xf4\xf4\xf4"
    if border:
        for x in range(W):
            for y in (0, 1, H - 2, H - 1):
                img[(y * W + x) * 3:(y * W + x) * 3 + 3] = b"\xff\xff\xff"
        for y in range(H):
            for x in (0, 1, W - 2, W - 1):
                img[(y * W + x) * 3:(y * W + x) * 3 + 3] = b"\xff\xff\xff"
    return img

def dhash(img):
    luma = []
    for gy in range(8):
        y0, y1 = gy * H // 8, (gy + 1) * H // 8
        for gx in range(9):
            x0, x1 = gx * W // 9, (gx + 1) * W // 9
            s = n = 0
            for y in range(y0, y1):
                for x in range(x0, x1):
                    i = (y * W + x) * 3
                    s += (img[i] * 77 + img[i+1] * 150 + img[i+2] * 29) >> 8
                    n += 1
            luma.append(s // n)
    bits = bit = 0
    for y in range(8):
        for x in range(8):
            if luma[y * 9 + x] > luma[y * 9 + x + 1]:
                bits |= 1 << bit
            bit += 1
    return bits

def sharp(img):
    luma = [((img[i] * 77 + img[i+1] * 150 + img[i+2] * 29) >> 8) for i in range(0, len(img), 3)]
    s = ss = 0.0
    n = 0
    for y in range(1, H - 1):
        for x in range(1, W - 1):
            i = y * W + x
            v = luma[i - W] + luma[i + W] + luma[i - 1] + luma[i + 1] - 4 * luma[i]
            s += v
            ss += v * v
            n += 1
    mean = s / n
    return ss / n - mean * mean

decoded = {}
for digit, border in (("1", False), ("2", False), ("3", False), ("4", True)):
    img = render(digit, border)
    ppm = os.path.join(out, f"{digit}.ppm")
    with open(ppm, "wb") as f:
        f.write(f"P6\n{W} {H}\n255\n".encode())
        f.write(img)
    jpg = os.path.join(out, f"cpv{digit}.jpg")
    subprocess.check_call(["ffmpeg", "-y", "-loglevel", "error", "-i", ppm, "-q:v", "3", jpg])
    os.remove(ppm)
    raw = subprocess.check_output(["ffmpeg", "-loglevel", "error", "-i", jpg, "-f", "rawvideo", "-pix_fmt", "rgb24", "pipe:1"])
    decoded[digit] = (dhash(raw), sharp(raw))

def ham(a, b):
    return (a ^ b).bit_count()

order = "1234"
for a, b in zip(order, order[1:]):
    dist = ham(decoded[a][0], decoded[b][0])
    if dist > 10:
        sys.exit(f"cpv{a} 和 cpv{b} 的距离是 {dist}，超不过 10 就不能成组")
best = max(order, key=lambda d: decoded[d][1])
if best != "4":
    sys.exit(f"最清晰的是 cpv{best}，应该是 cpv4，否则第一张不是「移走」")
PY

# ---------- 媒体库只留这四张 ----------

adb shell mkdir -p "$DIR" "$STASH"
need_scan=0
for n in 1 2 3 4; do
  src="$OUT/fixtures/cpv$n.jpg"
  dst="$DIR/cpv$n.jpg"
  local_size=$(wc -c < "$src" | tr -d ' ')
  remote_size=$(adb shell "if [ -f '$dst' ]; then wc -c < '$dst'; fi" 2>/dev/null | tr -d '\r' || true)
  if [[ "$remote_size" != "$local_size" ]]; then
    adb push "$src" "$dst" >/dev/null
    need_scan=1
  fi
done

query_images() {
  adb shell content query --uri content://media/external/images/media \
    --projection _id:_display_name:_data:datetaken:date_added:_size > "$OUT/media.txt" || true
}

query_images
extra=$(python3 - "$OUT/media.txt" "$OUT/stash.list" << 'PY'
import sys
rows = []
for line in open(sys.argv[1], encoding="utf-8", errors="replace"):
    if "_id=" not in line:
        continue
    def field(key):
        i = line.find(key + "=")
        if i < 0:
            return ""
        rest = line[i + len(key) + 1:]
        cut = rest.find(", ")
        return (rest if cut < 0 else rest[:cut]).strip()
    name = field("_display_name")
    if name in {f"cpv{n}.jpg" for n in (1, 2, 3, 4)}:
        continue
    rows.append(f"{field('_id')}|{name}|{field('_data')}")
open(sys.argv[2], "w").write(("\n".join(rows) + "\n") if rows else "")
print(len(rows))
PY
)
if [[ "$extra" != "0" ]]; then
  say "把另外 ${extra} 张图片挪到 $STASH"
  cat > "$OUT/stash.sh" << 'EOS'
set -e
mkdir -p /data/local/tmp/cp-verify-stash
while IFS='|' read -r id name path; do
  [ -n "$id" ] || continue
  if [ -n "$path" ] && [ "$path" != NULL ] && [ -f "$path" ]; then
    cp -a "$path" "/data/local/tmp/cp-verify-stash/$id"
  fi
  content delete --uri "content://media/external/images/media/$id" >/dev/null
done < /data/local/tmp/cp-verify-stash.list
EOS
  adb push "$OUT/stash.list" /data/local/tmp/cp-verify-stash.list >/dev/null
  adb push "$OUT/stash.sh" /data/local/tmp/cp-verify-stash.sh >/dev/null
  adb shell sh /data/local/tmp/cp-verify-stash.sh
  need_scan=1
fi

query_images
missing=$(python3 - "$OUT/media.txt" << 'PY'
import sys
found = set()
for line in open(sys.argv[1], encoding="utf-8", errors="replace"):
    for n in (1, 2, 3, 4):
        if f"_display_name=cpv{n}.jpg" in line:
            found.add(n)
missing = [n for n in (1, 2, 3, 4) if n not in found]
print("".join(str(n) for n in missing))
PY
)
if [[ -n "$missing" ]]; then
  need_scan=1
fi
if [[ "$need_scan" == "1" ]]; then
  say "扫描新增的四张"
  adb shell content call --uri content://media --method scan_volume --arg external_primary >/dev/null
  query_images
fi

python3 - "$OUT/media.txt" "$OUT/dates.sh" "$BASE_TAKEN" << 'PY'
import sys
base = int(sys.argv[3])
want = {}
for n in (1, 2, 3, 4):
    want[f"cpv{n}.jpg"] = base + (n - 1) * 2000
cmds = []
seen = set()
for line in open(sys.argv[1], encoding="utf-8", errors="replace"):
    if "_display_name=cpv" not in line:
        continue
    def field(key):
        i = line.find(key + "=")
        if i < 0:
            return ""
        rest = line[i + len(key) + 1:]
        cut = rest.find(", ")
        return (rest if cut < 0 else rest[:cut]).strip()
    name = field("_display_name")
    if name not in want or name in seen:
        continue
    seen.add(name)
    taken = field("datetaken")
    if taken != str(want[name]):
        cmds.append(
            f"content update --uri content://media/external/images/media/{field('_id')} --bind datetaken:l:{want[name]}"
        )
body = ("set -e\n" + "\n".join(cmds) + "\n") if cmds else ""
open(sys.argv[2], "w").write(body)
missing = [n for n in (1, 2, 3, 4) if f"cpv{n}.jpg" not in seen]
if missing:
    sys.exit("媒体库里没有 " + " ".join(f"cpv{n}.jpg" for n in missing))
PY
if [[ -s "$OUT/dates.sh" ]]; then
  adb push "$OUT/dates.sh" /data/local/tmp/cp-verify-dates.sh >/dev/null
  adb shell sh /data/local/tmp/cp-verify-dates.sh
fi

# ---------- 打开相似，必要时从垃圾桶把这四张移出来 ----------

adb shell input keyevent KEYCODE_WAKEUP >/dev/null
adb shell wm dismiss-keyguard >/dev/null || true
adb shell pm grant "$PKG" android.permission.READ_MEDIA_IMAGES
adb shell pm grant "$PKG" android.permission.READ_MEDIA_VIDEO || true
adb shell am force-stop "$PKG"
adb shell am start -n "$PKG/.MainActivity" >/dev/null
sleep 1.2

leave_compare() {
  local i
  for i in 1 2 3; do
    snap_text
    if has_text "照片"; then
      return 0
    fi
    if has_text "返回"; then
      adb shell input keyevent 4
      sleep 0.4
      continue
    fi
    return 0
  done
}

goto_similar() {
  leave_compare
  snap_text
  if has_text "照片"; then
    tap_text "照片" bottom
  fi
  snap_text
  has_text "相似" || fail "找不到「相似」"
  tap_text "相似"
}

wait_group() {
  local i
  for i in $(seq 1 25); do
    snap_text
    if has_text "正在比对"; then
      sleep 0.8
      continue
    fi
    if has_text "cpv1.jpg"; then
      return 0
    fi
    if has_text "没有找到相似照片"; then
      return 1
    fi
    sleep 0.5
  done
  return 1
}

restore_from_trash() {
  say "这四张在垃圾桶里，移出来再用"
  tap_text "垃圾桶" bottom
  sleep 0.8
  snap_text
  has_text "cpv1.jpg" || fail "相似列表和垃圾桶里都没有 cpv1.jpg"
  tap_text "选择"
  local n
  for n in 1 2 3 4; do
    tap_text "cpv${n}.jpg"
  done
  tap_text "移出垃圾桶"
  sleep 1.2
}

goto_similar
if ! wait_group; then
  restore_from_trash
  adb shell am force-stop "$PKG"
  adb shell am start -n "$PKG/.MainActivity" >/dev/null
  sleep 1.2
  goto_similar
  wait_group || fail "移出来之后这四张还是没有成组"
fi
tap_text "cpv1.jpg"

snap_text
require_text "1 / 4"
require_text "移走 3 张"
require_text "cpv1.jpg，移走"
require_text "cpv2.jpg，移走"
require_text "cpv3.jpg，移走"
require_text "cpv4.jpg，留下"
say "1/4  胶片 4 张  移走 3 张"

# ---------- 按住：提示。松手后 1 秒内再滑两下，合成「已移走 3 张」，停在 1/1 ----------

adb shell 'input motionevent DOWN 540 780; input motionevent MOVE 540 980; input motionevent MOVE 540 1180; input motionevent MOVE 540 1380; input motionevent MOVE 540 1580'
sleep 0.5
adb exec-out screencap -p > "$OUT/01-cue.png"
snap_text
require_text "松手移到垃圾桶"
require_text "1 / 4"
require_text "移走 3 张"
require_text "cpv1.jpg，移走"
say "按住  松手移到垃圾桶"

adb shell screenrecord --time-limit 4 /sdcard/cp-verify-fly.mp4 >/dev/null 2>&1 &
rec_pid=$!
sleep 0.5
adb shell input motionevent UP 540 1750
sleep 0.35
adb shell input swipe 540 780 540 1750 180
sleep 0.2
adb shell input swipe 540 780 540 1750 180
sleep 0.8
snap_text
require_text "1 / 1"
require_text "已移走 3 张"
require_text "cpv4.jpg，留下"
forbid_text "cpv1.jpg"
forbid_text "cpv2.jpg"
forbid_text "cpv3.jpg"
say "1/1  已移走 3 张  胶片只剩 cpv4"

sleep 3
adb exec-out screencap -p > "$OUT/02-still-one.png"
snap_text
require_text "1 / 1"
forbid_text "cpv1.jpg"
say "停 3 秒后仍是 1/1"

adb shell input swipe 540 780 540 1750 180
sleep 1.0
# 回到列表时可能还在「正在比对」，等它结束再看这组在不在。
for _ in 1 2 3 4 5 6 7 8 9 10; do
  snap_text
  if has_text "正在比对"; then
    sleep 0.6
    continue
  fi
  break
done
adb exec-out screencap -p > "$OUT/03-list.png"
forbid_text "1 / 1"
forbid_text "cpv1.jpg"
forbid_text "cpv4.jpg"
require_text "相似"
say "回到列表，这组没了"

wait "$rec_pid" || true
if adb pull /sdcard/cp-verify-fly.mp4 "$OUT/fly.mp4" >/dev/null 2>&1; then
  rm -rf "$OUT/frames"
  mkdir -p "$OUT/frames"
  ffmpeg -y -loglevel error -i "$OUT/fly.mp4" -vf fps=10 "$OUT/frames/f%02d.png" || true
  python3 - "$OUT/frames" "$OUT/02-fly.png" << 'PY' || true
import os, subprocess, sys
folder, dest = sys.argv[1], sys.argv[2]
w, h = 1080, 2400
picked = None
for name in sorted(os.listdir(folder)):
    if not name.endswith(".png"):
        continue
    path = os.path.join(folder, name)
    raw = subprocess.check_output(
        ["ffmpeg", "-loglevel", "error", "-i", path, "-f", "rawvideo", "-pix_fmt", "gray8", "-vframes", "1", "pipe:1"]
    )
    if len(raw) != w * h:
        continue
    def band(y0, y1):
        total = 0
        for y in range(y0, y1):
            total += sum(raw[y * w:(y + 1) * w])
        return total / ((y1 - y0) * w)
    # 下一张已经在中间，上一张还贴在胶片条上方，这一帧才是飞出。
    center, bottom = band(900, 1200), band(1650, 1850)
    if center > 80 and bottom > 70:
        picked = path
        break
if picked:
    os.replace(picked, dest)
PY
fi

say "截图：$OUT/01-cue.png  $OUT/02-still-one.png  $OUT/03-list.png"
if [[ -f "$OUT/02-fly.png" ]]; then
  say "飞出一帧：$OUT/02-fly.png"
else
  say "飞出那一帧没抽到。功能检查已经通过。"
fi
