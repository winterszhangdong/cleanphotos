#!/usr/bin/env python3
"""
Builds the offline bilingual city/county coordinate database (places_v1.bin)
for CleanPhotos from Natural Earth (Public Domain) and GeoNames China (CC BY 4.0).

Output format (little-endian):
  Header (16 bytes):
    0..4   magic: b"CPPL"
    4..6   uint16: version = 1
    6..8   uint16: flags = 0
    8..12  uint32: recordCount
    12..16 uint32: stringCount
  Records (recordCount * 12 bytes, sorted ascending by latE5, then lonE5):
    int32  latE5   = round(lat * 100_000)
    int32  lonE5   = round(lon * 100_000)
    uint16 zhIndex
    uint16 enIndex
  String pool (stringCount entries):
    uint8  utf8Len
    bytes  utf8Bytes[utf8Len]
"""

from __future__ import annotations

import io
import json
import math
import os
import re
import struct
import sys
import urllib.request
import zipfile
from pathlib import Path

NE_URL = (
    "https://raw.githubusercontent.com/nvkelso/natural-earth-vector/"
    "master/geojson/ne_10m_populated_places.geojson"
)
CN_URL = "https://download.geonames.org/export/dump/CN.zip"

ROOT = Path(__file__).resolve().parent.parent
OUT_PATH = ROOT / "ios" / "CleanPhotos" / "Resources" / "places_v1.bin"

AUTONOMOUS_ETHNIC_SUFFIX_RE = re.compile(
    r"(?:蒙古族|回族|藏族|维吾尔族|苗族|彝族|壮族|布依族|朝鲜族|满族|侗族|瑶族|白族|"
    r"土家族|哈尼族|哈萨克族|傣族|黎族|傈僳族|佤族|畲族|高山族|拉祜族|水族|东乡族|"
    r"纳西族|景颇族|柯尔克孜族|土族|达斡尔族|仫佬族|羌族|布朗族|撒拉族|毛南族|仡佬族|"
    r"锡伯族|阿昌族|普米族|塔吉克族|怒族|乌孜别克族|俄罗斯族|鄂温克族|德昂族|保安族|"
    r"裕固族|京族|塔塔尔族|独龙族|鄂伦春族|赫哲族|门巴族|珞巴族|基诺族|各族|自治)+$"
)

CN_EN_SUFFIXES = (
    " Uyghur Autonomous Region",
    " Hui Autonomous Region",
    " Zhuang Autonomous Region",
    " Autonomous Region",
    " Autonomous Prefecture",
    " Zangzu Zizhizhou",
    " Baizu Zizhizhou",
    " Daizu Zizhizhou",
    " Miaozu Dongzu Zizhizhou",
    " Miaozu Tujiazu Zizhizhou",
    " Tujiazu Miaozu Zizhizhou",
    " Buyizu Miaozu Zizhizhou",
    " Yizu Zizhizhou",
    " Lisuzu Zizhizhou",
    " Hasakezu Zizhizhou",
    " Ke'erkezi Zizhizhou",
    " Mengguzu Zizhizhou",
    " Chaoxianzu Zizhizhou",
    " Qiangzu Zizhizhou",
    " Zizhizhou",
    " Zizhixian",
    " Zizhiqi",
    " Special Administrative Region",
    " Municipality",
    " Prefecture",
    " District",
    " County",
    " City",
    " Diqu",
    " Meng",
    " Shi",
    " Xian",
    " Qu",
)

CN_CITY_EN_OVERRIDES = {
    "Kezilesu": "Kizilsu",
    "Rikaze": "Shigatse",
    "Qamdo": "Chamdo",
    "Nagqu": "Nagqu",
    "Xianggelila": "Shangri-La",
    "Ürümqi": "Urumqi",
    "Urumqi": "Urumqi",
    "Hohhot": "Hohhot",
}

MUNICIPALITY_ZH_OVERRIDES = {
    "北京市": ("北京", "Beijing"),
    "北京": ("北京", "Beijing"),
    "上海市": ("上海", "Shanghai"),
    "上海": ("上海", "Shanghai"),
    "天津市": ("天津", "Tianjin"),
    "天津": ("Tianjin", "Tianjin"),
    "重庆市": ("重庆", "Chongqing"),
    "重庆": ("重庆", "Chongqing"),
}
MUNICIPALITY_ZH_OVERRIDES["天津市"] = ("天津", "Tianjin")
MUNICIPALITY_ZH_OVERRIDES["天津"] = ("天津", "Tianjin")

# GeoNames ADM1 codes for the four direct-administered municipalities
CN_MUNICIPALITY_CODES = {
    "22": ("北京", "Beijing"),
    "23": ("上海", "Shanghai"),
    "28": ("天津", "Tianjin"),
    "33": ("重庆", "Chongqing"),
}

ZH_KEEP_2CHAR_SPECIAL = {
    "沙县",
    "赵县",
    "代县",
    "易县",
    "蔚县",
    "魏县",
    "磁县",
    "涉县",
    "献县",
    "景县",
    "雄县",
    "蠡县",
    "唐县",
    "完县",
    "沛县",
    "萧县",
    "歙县",
    "黟县",
    "泾县",
    "郎溪",
    "随县",
    "忠县",
    "丰都",
    "垫江",
    "荣县",
    "渠县",
    "泸县",
    "通县",
    "彬县",
    "户县",
    "眉县",
    "陇县",
    "礼县",
    "成县",
    "徽县",
    "环县",
    "华县",
    "蒲县",
    "岚县",
    "兴县",
    "应县",
    "夏县",
    "绛县",
    "隰县",
    "吉县",
    "沁县",
    "盂县",
    "寿县",
    "凤县",
    "勉县",
    "洋县",
    "留坝",
    "单县",
    "曹县",
    "莒县",
    "费县",
    "莘县",
    "冠县",
    "范县",
    "滑县",
    "浚县",
    "杞县",
    "睢县",
    "叶县",
    "郏县",
    "泌阳",
    "道县",
    "宁远",
    "零陵",
    "梅县",
    "连县",
    "英德",
    "合浦",
    "宾阳",
    "横县",
    "苍梧",
    "藤县",
    "融安",
    "宜山",
    "开县",
    "巫山",
    "云阳",
    "奉节",
    "酉阳",
    "秀山",
    "彭水",
    "黔江",
    "石柱",
    "昌县",
    "岷县",
    "文县",
    "康县",
    "宕昌",
    "西和",
    "清水",
    "礼泉",
    "泾阳",
    "三原",
    "富平",
    "蒲城",
    "白水",
    "合阳",
    "澄城",
    "韩城",
    "大荔",
    "潼关",
    "华阴",
    "商南",
    "山阳",
    "镇安",
    "柞水",
    "丹凤",
    "洛南",
}


def is_cjk_only(text: str) -> bool:
    if not text:
        return False
    for ch in text:
        if not ("\u4e00" <= ch <= "\u9fff"):
            return False
    return True


def has_cjk(text: str) -> bool:
    return any("\u4e00" <= ch <= "\u9fff" for ch in text)


def clean_zh_admin(raw: str, strip_xian: bool = True) -> str:
    s = raw.strip()
    if not s:
        return ""
    if s in MUNICIPALITY_ZH_OVERRIDES:
        return MUNICIPALITY_ZH_OVERRIDES[s][0]
    for suffix in ("自治区", "自治州", "自治县", "自治旗", "林区", "特区", "地区", "新区"):
        if s.endswith(suffix) and len(s) - len(suffix) >= 2:
            s = s[: -len(suffix)]
            break
    # Strip trailing ethnic autonomous words left after removing 自治州/自治县, e.g. 大理白族 -> 大理
    if len(s) > 2:
        cleaned = AUTONOMOUS_ETHNIC_SUFFIX_RE.sub("", s)
        if len(cleaned) >= 2:
            s = cleaned
    if s.endswith(("市", "盟")) and len(s) >= 3:
        s = s[:-1]
    elif strip_xian and s.endswith("县") and len(s) >= 3 and s not in ZH_KEEP_2CHAR_SPECIAL:
        s = s[:-1]
    elif s.endswith("旗") and len(s) >= 4:
        s = s[:-1]
    return s


def clean_en_admin(raw: str) -> str:
    s = raw.strip()
    if not s:
        return ""
    changed = True
    while changed:
        changed = False
        for suf in CN_EN_SUFFIXES:
            if s.endswith(suf) and len(s) > len(suf) + 1:
                s = s[: -len(suf)].strip()
                changed = True
                break
    # Strip trailing ethnic group romanization if followed nothing (rare leftover like "Dali Bai")
    s = re.sub(r"\s+(?:Bai|Tibetan|Dai|Yi|Hui|Lisu|Hani|Miao|Dong|Tujia|Buyi|Kazak|Mongol|Korean)\s*$", "", s).strip()
    return CN_CITY_EN_OVERRIDES.get(s, s)


def pick_cn_zh_from_alternates(alt_col: str, prefer_suffixes: tuple[str, ...]) -> str:
    alts = [a.strip() for a in alt_col.split(",") if a.strip() and is_cjk_only(a.strip())]
    if not alts:
        return ""
    # Prefer simplified Chinese admin names ending with known suffix
    for suf in prefer_suffixes:
        candidates = [a for a in alts if a.endswith(suf)]
        if candidates:
            # Prefer shorter clean form, excluding weird variants
            return min(candidates, key=len)
    # Fallback: shortest 2+ char CJK string
    longer = [a for a in alts if len(a) >= 2]
    return min(longer, key=len) if longer else alts[0]


def fetch_bytes(url: str) -> bytes:
    req = urllib.request.Request(url, headers={"User-Agent": "CleanPhotos-PlaceDB-Builder/1.0"})
    with urllib.request.urlopen(req, timeout=45) as resp:
        return resp.read()


def load_natural_earth() -> list[tuple[float, float, str, str, int]]:
    print("Downloading Natural Earth populated places...")
    raw = fetch_bytes(NE_URL)
    feats = json.loads(raw.decode("utf-8"))["features"]
    out: list[tuple[float, float, str, str, int]] = []
    for f in feats:
        p = f["properties"]
        lat = p.get("LATITUDE")
        lon = p.get("LONGITUDE")
        if lat is None or lon is None:
            continue
        name = (p.get("NAME") or "").strip()
        name_en = (p.get("NAME_EN") or name).strip()
        if name == "New York":
            name_en = "New York"
        elif name_en == "Hong Kong SAR":
            name_en = "Hong Kong"
        elif name_en == "Macau SAR":
            name_en = "Macau"
        name_zh = (p.get("NAME_ZH") or "").strip()
        if not name_en:
            continue
        if not name_zh:
            name_zh = name_en
        iso = (p.get("ISO_A2") or "").strip()
        if iso == "CN":
            name_zh = clean_zh_admin(name_zh)
            name_en = clean_en_admin(name_en)
        else:
            # Normalize a few TW/HK/MO suffix artifacts if present in NAME_ZH
            if iso == "TW" and name_zh.endswith("区") and len(name_zh) >= 3:
                name_zh = name_zh[:-1]
            elif iso in ("HK", "MO") and name_zh.endswith("市"):
                name_zh = name_zh[:-1]
        pop = int(p.get("POP_MAX") or 0)
        # Priority 200 for Natural Earth curated global places
        out.append((float(lat), float(lon), name_zh, name_en, 200 + min(50, pop // 200_000)))
    print(f"  Natural Earth loaded: {len(out)} places")
    return out


def load_geonames_cn() -> list[tuple[float, float, str, str, int]]:
    print("Downloading GeoNames CN.zip...")
    zbytes = fetch_bytes(CN_URL)
    with zipfile.ZipFile(io.BytesIO(zbytes)) as zf:
        raw = zf.read("CN.txt").decode("utf-8")

    lines = raw.splitlines()
    adm2_map: dict[tuple[str, str], tuple[str, str]] = {}

    for line in lines:
        cols = line.split("\t")
        if len(cols) < 15:
            continue
        if cols[7] == "ADM2":
            c1, c2 = cols[10], cols[11]
            zh_raw = pick_cn_zh_from_alternates(
                cols[3], ("市", "自治州", "地区", "盟")
            )
            zh = clean_zh_admin(zh_raw)
            en = clean_en_admin(cols[1])
            if zh and en:
                adm2_map[(c1, c2)] = (zh, en)

    out: list[tuple[float, float, str, str, int]] = []
    # Add populated seats (PPLC/PPLA/PPLA2) and ADM2 prefectures
    for line in lines:
        cols = line.split("\t")
        if len(cols) < 15:
            continue
        fcode = cols[7]
        fclass = cols[6]
        if fclass == "P" and fcode in ("PPLC", "PPLA", "PPLA2"):
            c1, c2 = cols[10], cols[11]
            zh_raw = pick_cn_zh_from_alternates(
                cols[3], ("市", "县", "自治州", "地区", "盟")
            )
            if zh_raw.endswith("区") and not zh_raw.endswith(("林区", "特区", "自治区")):
                parent = CN_MUNICIPALITY_CODES.get(c1) or adm2_map.get((c1, c2))
                if parent:
                    lat, lon = float(cols[4]), float(cols[5])
                    out.append((lat, lon, parent[0], parent[1], 190))
                    continue
            zh = clean_zh_admin(zh_raw)
            en = clean_en_admin(cols[1])
            if zh and en:
                lat, lon = float(cols[4]), float(cols[5])
                out.append((lat, lon, zh, en, 190))
        elif fcode == "ADM2":
            c1, c2 = cols[10], cols[11]
            pair = adm2_map.get((c1, c2))
            if not pair:
                continue
            lat, lon = float(cols[4]), float(cols[5])
            out.append((lat, lon, pair[0], pair[1], 180))

    # Add ADM3 districts/counties/county-level cities
    district_count = 0
    county_count = 0
    for line in lines:
        cols = line.split("\t")
        if len(cols) < 15 or cols[7] != "ADM3":
            continue
        c1, c2 = cols[10], cols[11]
        lat, lon = float(cols[4]), float(cols[5])
        zh_raw = pick_cn_zh_from_alternates(
            cols[3], ("新区", "区", "自治县", "县", "市", "自治旗", "旗")
        )
        if not zh_raw:
            continue
        parent = CN_MUNICIPALITY_CODES.get(c1) or adm2_map.get((c1, c2))

        # Urban districts ("区" / "新区") resolve to parent prefecture/municipality display name
        # while preserving exact district centroid coordinates for tight urban accuracy.
        if zh_raw.endswith("区") and not zh_raw.endswith(("林区", "特区", "自治区")):
            if parent:
                out.append((lat, lon, parent[0], parent[1], 150))
                district_count += 1
                continue

        zh = clean_zh_admin(zh_raw)
        en = clean_en_admin(cols[1])
        if not zh:
            continue
        if not en:
            en = parent[1] if parent else zh
        out.append((lat, lon, zh, en, 140))
        county_count += 1

    print(
        f"  GeoNames CN loaded: {len(adm2_map)} ADM2, "
        f"{district_count} ADM3 urban districts -> parent city, {county_count} ADM3 counties/cities"
    )
    return out


def deduplicate(
    entries: list[tuple[float, float, str, str, int]]
) -> list[tuple[int, int, str, str]]:
    # Sort descending by priority so higher-curated entries win nearby grid buckets
    ordered = sorted(entries, key=lambda x: (-x[4], x[2], x[3]))
    # ~0.018 deg (~2 km) grid cells for spatial deduplication
    bucket_deg = 0.018
    occupied: dict[tuple[int, int], list[tuple[float, float, str]]] = {}
    kept: list[tuple[int, int, str, str]] = []

    for lat, lon, zh, en, _prio in ordered:
        if not (-90.0 <= lat <= 90.0 and -180.0 <= lon <= 180.0):
            continue
        if abs(lat) < 0.0001 and abs(lon) < 0.0001:
            continue
        zh_b = zh.encode("utf-8")
        en_b = en.encode("utf-8")
        if len(zh_b) == 0 or len(en_b) == 0 or len(zh_b) > 255 or len(en_b) > 255:
            continue
        gx = int(math.floor(lat / bucket_deg))
        gy = int(math.floor(lon / bucket_deg))
        too_close = False
        for dx in (-1, 0, 1):
            for dy in (-1, 0, 1):
                for olat, olon, ozh in occupied.get((gx + dx, gy + dy), ()):
                    if abs(lat - olat) < 0.018 and abs(lon - olon) < 0.018:
                        too_close = True
                        break
                    # Same city name within ~12km -> skip duplicate
                    if ozh == zh and abs(lat - olat) < 0.1 and abs(lon - olon) < 0.1:
                        too_close = True
                        break
                if too_close:
                    break
            if too_close:
                break
        if too_close:
            continue

        occupied.setdefault((gx, gy), []).append((lat, lon, zh))
        lat_e5 = int(round(lat * 100_000))
        lon_e5 = int(round(lon * 100_000))
        kept.append((lat_e5, lon_e5, zh, en))

    kept.sort(key=lambda r: (r[0], r[1]))
    return kept


def encode_binary(records: list[tuple[int, int, str, str]]) -> bytes:
    strings: list[str] = []
    str_idx: dict[str, int] = {}

    def intern(s: str) -> int:
        idx = str_idx.get(s)
        if idx is None:
            idx = len(strings)
            if idx > 65535:
                raise ValueError("String pool exceeded UInt16 limit")
            str_idx[s] = idx
            strings.append(s)
        return idx

    rec_bytes = bytearray()
    for lat_e5, lon_e5, zh, en in records:
        zi = intern(zh)
        ei = intern(en)
        rec_bytes.extend(struct.pack("<iiHH", lat_e5, lon_e5, zi, ei))

    pool_bytes = bytearray()
    for s in strings:
        raw = s.encode("utf-8")
        assert len(raw) <= 255
        pool_bytes.append(len(raw))
        pool_bytes.extend(raw)

    header = struct.pack("<4sHHII", b"CPPL", 1, 0, len(records), len(strings))
    return bytes(header + rec_bytes + pool_bytes)


def python_lookup(data: bytes, lat: float, lon: float, max_km: float = 100.0) -> tuple[str, str] | None:
    magic, ver, _flags, rec_count, str_count = struct.unpack_from("<4sHHII", data, 0)
    assert magic == b"CPPL" and ver == 1
    offset = 16
    records = []
    for _ in range(rec_count):
        records.append(struct.unpack_from("<iiHH", data, offset))
        offset += 12
    pool = []
    for _ in range(str_count):
        n = data[offset]
        offset += 1
        pool.append(data[offset : offset + n].decode("utf-8"))
        offset += n
    assert offset == len(data)

    dlat_e5 = int(math.ceil((max_km / 110.574) * 100_000))
    target_e5 = int(round(lat * 100_000))
    lo_lat = target_e5 - dlat_e5
    hi_lat = target_e5 + dlat_e5

    # Binary search lower bound
    lo, hi = 0, rec_count
    while lo < hi:
        mid = (lo + hi) // 2
        if records[mid][0] < lo_lat:
            lo = mid + 1
        else:
            hi = mid

    best_km = max_km + 1e-6
    best_pair = None
    cos_lat = math.cos(math.radians(lat))
    r_earth = 6371.0
    lat1 = math.radians(lat)
    lon1 = math.radians(lon)

    for i in range(lo, rec_count):
        rlat_e5, rlon_e5, zi, ei = records[i]
        if rlat_e5 > hi_lat:
            break
        rlat = rlat_e5 / 100_000.0
        rlon = rlon_e5 / 100_000.0
        # Quick planar bound before trig
        dx = (rlon - lon) * 111.32 * cos_lat
        dy = (rlat - lat) * 110.574
        if abs(dx) > max_km * 1.1 or abs(dy) > max_km * 1.1:
            continue
        lat2 = math.radians(rlat)
        lon2 = math.radians(rlon)
        dphi = lat2 - lat1
        dlamb = lon2 - lon1
        a = math.sin(dphi / 2) ** 2 + math.cos(lat1) * math.cos(lat2) * math.sin(dlamb / 2) ** 2
        km = 2 * r_earth * math.asin(min(1.0, math.sqrt(a)))
        if km <= best_km:
            best_km = km
            best_pair = (pool[zi], pool[ei])
    return best_pair


def verify_output(data: bytes) -> None:
    cases = [
        ((39.9219, 116.4435), "北京", "Beijing", "Beijing Chaoyang"),
        ((31.2215, 121.5444), "上海", "Shanghai", "Shanghai Pudong"),
        ((24.4455, 118.0825), "厦门", "Xiamen", "Xiamen Siming"),
        ((30.2592, 120.1303), "杭州", "Hangzhou", "Hangzhou West Lake"),
        ((24.7753, 110.4969), "阳朔", "Yangshuo", "Yangshuo"),
        ((25.6961, 100.1636), "大理", "Dali", "Dali"),
        ((27.8269, 99.7064), "香格里拉", "Shangri-La", "Shangri-La"),
        ((30.6586, 104.0648), "成都", "Chengdu", "Chengdu"),
        ((18.2528, 109.5119), "三亚", "Sanya", "Sanya"),
        ((25.0330, 121.5654), "台北", "Taipei", "Taipei"),
        ((22.3193, 114.1694), "香港", "Hong Kong", "Hong Kong"),
        ((35.6762, 139.6503), "东京", "Tokyo", "Tokyo"),
        ((35.0116, 135.7681), "京都", "Kyoto", "Kyoto"),
        ((37.5665, 126.9780), "首尔", "Seoul", "Seoul"),
        ((13.7563, 100.5018), "曼谷", "Bangkok", "Bangkok"),
        ((1.3521, 103.8198), "新加坡", "Singapore", "Singapore"),
        ((48.8566, 2.3522), "巴黎", "Paris", "Paris"),
        ((51.5074, -0.1278), "伦敦", "London", "London"),
        ((40.7128, -74.0060), "纽约", "New York", "New York"),
        ((37.7749, -122.4194), "旧金山", "San Francisco", "San Francisco"),
        ((-33.8688, 151.2093), "悉尼", "Sydney", "Sydney"),
    ]
    for (lat, lon), want_zh, want_en, label in cases:
        got = python_lookup(data, lat, lon)
        print(f"  Verify {label:20s} -> {got}")
        assert got is not None, f"Missing place for {label}"
        assert got[0] == want_zh, f"{label}: expected zh={want_zh}, got {got[0]}"
        assert got[1] == want_en, f"{label}: expected en={want_en}, got {got[1]}"

    ocean = python_lookup(data, 20.0, -150.0)
    print(f"  Verify Mid-Pacific          -> {ocean}")
    assert ocean is None, f"Expected None for ocean, got {ocean}"


def main() -> int:
    ne = load_natural_earth()
    cn = load_geonames_cn()
    merged = deduplicate(ne + cn)
    data = encode_binary(merged)
    OUT_PATH.parent.mkdir(parents=True, exist_ok=True)
    OUT_PATH.write_bytes(data)
    print(f"Wrote {len(merged)} records ({len(data) / 1024:.1f} KB) to {OUT_PATH}")
    verify_output(data)
    print("All spot checks passed!")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
