#!/usr/bin/env python3
"""Builds simplified Korea sido and sigungu GeoJSON assets for FarmFinder."""
import json
import math
import os
import urllib.request

PROVINCES_URL = (
    "https://raw.githubusercontent.com/southkorea/southkorea-maps/master/"
    "kostat/2018/json/skorea-provinces-2018-geo.json"
)
MUNICIPALITIES_URL = (
    "https://raw.githubusercontent.com/southkorea/southkorea-maps/master/"
    "kostat/2018/json/skorea-municipalities-2018-geo.json"
)
SUBMUNICIPALITIES_URL = (
    "https://raw.githubusercontent.com/southkorea/southkorea-maps/master/"
    "kostat/2018/json/skorea-submunicipalities-2018-geo.json"
)

SIDO_RENAME_BY_CODE = {
    "11": "서울특별시",
    "21": "부산광역시",
    "22": "대구광역시",
    "23": "인천광역시",
    "24": "광주광역시",
    "25": "대전광역시",
    "26": "울산광역시",
    "29": "세종특별자치시",
    "31": "경기도",
    "32": "강원특별자치도",
    "33": "충청북도",
    "34": "충청남도",
    "35": "전북특별자치도",
    "36": "전라남도",
    "37": "경상북도",
    "38": "경상남도",
    "39": "제주특별자치도",
}

SIDO_TO_CODE = {v: k for k, v in SIDO_RENAME_BY_CODE.items()}

MULTI_GU_CITIES = (
    "수원시",
    "성남시",
    "안양시",
    "안산시",
    "고양시",
    "용인시",
    "청주시",
    "천안시",
    "전주시",
    "포항시",
    "창원시",
)

METRO_LABEL_OVERRIDES = {
    "11": [126.98, 37.56],
    "21": [129.08, 35.18],
    "22": [128.60, 35.87],
    "23": [126.55, 37.48],
    "24": [126.85, 35.16],
    "25": [127.38, 36.35],
    "26": [129.31, 35.54],
    "29": [127.29, 36.56],
    "31": [127.32, 37.26],
}


def perp_dist(pt, a, b):
    x, y = pt
    x1, y1 = a
    x2, y2 = b
    dx = x2 - x1
    dy = y2 - y1
    if dx == 0 and dy == 0:
        return math.hypot(x - x1, y - y1)
    t = ((x - x1) * dx + (y - y1) * dy) / (dx * dx + dy * dy)
    t = max(0.0, min(1.0, t))
    proj_x = x1 + t * dx
    proj_y = y1 + t * dy
    return math.hypot(x - proj_x, y - proj_y)


def douglas_peucker(pts, tol):
    if len(pts) <= 4:
        return pts
    # iterative stack-based Douglas-Peucker
    keep = [False] * len(pts)
    keep[0] = True
    keep[-1] = True
    stack = [(0, len(pts) - 1)]
    while stack:
        start, end = stack.pop()
        if end - start <= 1:
            continue
        max_d = -1.0
        idx = -1
        a, b = pts[start], pts[end]
        for i in range(start + 1, end):
            d = perp_dist(pts[i], a, b)
            if d > max_d:
                max_d = d
                idx = i
        if max_d > tol and idx != -1:
            keep[idx] = True
            stack.append((start, idx))
            stack.append((idx, end))
    return [pts[i] for i, k in enumerate(keep) if k]


def clean_ring(coords, tol):
    # Remove duplicate closing point if present before DP
    pts = [(float(p[0]), float(p[1])) for p in coords]
    if len(pts) >= 2 and pts[0] == pts[-1]:
        pts = pts[:-1]
    if len(pts) < 3:
        return None
    # Split at halfway to preserve closed-ring loop under open-polyline DP
    mid = len(pts) // 2
    half1 = douglas_peucker(pts[: mid + 1], tol)
    half2 = douglas_peucker(pts[mid:] + [pts[0]], tol)
    merged = half1[:-1] + half2[:-1]
    rounded = []
    for lon, lat in merged:
        pt = [round(lon, 3), round(lat, 3)]
        if not rounded or rounded[-1] != pt:
            rounded.append(pt)
    if len(rounded) < 3:
        # fallback keeping raw rounded minimal ring
        rounded = [[round(p[0], 3), round(p[1], 3)] for p in pts]
    if rounded and rounded[0] != rounded[-1]:
        rounded.append(list(rounded[0]))
    if len(rounded) < 4:
        return None
    return rounded


def ring_bbox(ring):
    lons = [p[0] for p in ring]
    lats = [p[1] for p in ring]
    return min(lons), min(lats), max(lons), max(lats)


def ring_area_proxy(ring):
    area = 0.0
    for i in range(len(ring) - 1):
        x1, y1 = ring[i]
        x2, y2 = ring[i + 1]
        area += x1 * y2 - x2 * y1
    return abs(area) * 0.5


def ring_centroid(ring):
    # Polygon centroid with fallback to bbox center
    a = 0.0
    cx = 0.0
    cy = 0.0
    for i in range(len(ring) - 1):
        x1, y1 = ring[i]
        x2, y2 = ring[i + 1]
        cross = x1 * y2 - x2 * y1
        a += cross
        cx += (x1 + x2) * cross
        cy += (y1 + y2) * cross
    if abs(a) > 1e-9:
        a *= 0.5
        return [round(cx / (6.0 * a), 3), round(cy / (6.0 * a), 3)]
    min_lon, min_lat, max_lon, max_lat = ring_bbox(ring)
    return [round((min_lon + max_lon) / 2, 3), round((min_lat + max_lat) / 2, 3)]


def extract_outer_rings(geom):
    gtype = geom.get("type")
    coords = geom.get("coordinates") or []
    outers = []
    if gtype == "Polygon":
        if coords:
            outers.append(coords[0])
    elif gtype == "MultiPolygon":
        for poly in coords:
            if poly:
                outers.append(poly[0])
    return outers


def process_rings(geom, tol, min_span):
    raw_outers = extract_outer_rings(geom)
    kept = []
    candidates = []
    for raw in raw_outers:
        cleaned = clean_ring(raw, tol)
        if not cleaned:
            continue
        min_lon, min_lat, max_lon, max_lat = ring_bbox(cleaned)
        area = ring_area_proxy(cleaned)
        candidates.append((area, max_lon - min_lon, max_lat - min_lat, cleaned))
        if (max_lon - min_lon) >= min_span or (max_lat - min_lat) >= min_span:
            kept.append((area, cleaned))
    if not kept and candidates:
        candidates.sort(key=lambda x: x[0], reverse=True)
        kept.append((candidates[0][0], candidates[0][3]))
    kept.sort(key=lambda x: x[0], reverse=True)
    rings = [r for _, r in kept]
    largest = rings[0] if rings else None
    return rings, largest


def split_city_gu(raw_name):
    for city in MULTI_GU_CITIES:
        if raw_name.startswith(city) and len(raw_name) > len(city):
            gu = raw_name[len(city) :].strip()
            return f"{city} {gu}", city
    return raw_name, ""


def fetch_json(url):
    req = urllib.request.Request(url, headers={"User-Agent": "Mozilla/5.0"})
    with urllib.request.urlopen(req, timeout=30) as resp:
        return json.loads(resp.read().decode("utf-8"))


def build_dataset(raw_geojson, level, tol, min_span):
    features_out = []
    min_lon_all, min_lat_all = 999.0, 999.0
    max_lon_all, max_lat_all = -999.0, -999.0

    for feat in raw_geojson.get("features", []):
        props = feat.get("properties", {})
        code = str(props.get("code", "")).strip()
        raw_name = str(props.get("name", "")).strip()
        if not code or not raw_name:
            continue

        rings, largest = process_rings(feat.get("geometry", {}), tol, min_span)
        if not rings or not largest:
            continue

        for r in rings:
            rmin_x, rmin_y, rmax_x, rmax_y = ring_bbox(r)
            min_lon_all = min(min_lon_all, rmin_x)
            min_lat_all = min(min_lat_all, rmin_y)
            max_lon_all = max(max_lon_all, rmax_x)
            max_lat_all = max(max_lat_all, rmax_y)

        if level == "sido":
            sido = SIDO_RENAME_BY_CODE.get(code, raw_name)
            name = sido
            parent_city = ""
            full_name = sido
            label_pos = METRO_LABEL_OVERRIDES.get(code, ring_centroid(largest))
        else:
            sido_code = code[:2]
            sido = SIDO_RENAME_BY_CODE.get(sido_code, "")
            if code == "37310":
                sido = "대구광역시"
            if code == "23030":
                raw_name = "미추홀구"
            name, parent_city = split_city_gu(raw_name)
            if code == "29010":
                name = "세종시"
                full_name = "세종특별자치시"
            else:
                full_name = sido if name == sido else f"{sido} {name}".strip()
            label_pos = ring_centroid(largest)

        features_out.append(
            {
                "code": code,
                "sido": sido,
                "name": name,
                "parentCity": parent_city,
                "fullName": full_name,
                "labelPos": label_pos,
                "rings": rings,
            }
        )

    features_out.sort(key=lambda f: f["code"])
    return {
        "level": level,
        "bbox": [
            round(min_lon_all, 3),
            round(min_lat_all, 3),
            round(max_lon_all, 3),
            round(max_lat_all, 3),
        ],
        "features": features_out,
    }


def build_emd_by_sido(emd_raw, sigungu_features, tol=0.0018, min_span=0.008):
    sig_by_code = {f["code"]: f for f in sigungu_features}
    buckets = {}

    for feat in emd_raw.get("features", []):
        props = feat.get("properties", {})
        code = str(props.get("code", "")).strip()
        raw_name = str(props.get("name", "")).strip()
        if not code or not raw_name:
            continue

        rings, largest = process_rings(feat.get("geometry", {}), tol, min_span)
        if not rings or not largest:
            continue

        c5 = code[:5]
        parent = sig_by_code.get(c5)
        if not parent:
            continue
        sido = parent["sido"]
        sido_code = SIDO_TO_CODE.get(sido, c5[:2])
        sigungu = "세종특별자치시" if sido == "세종특별자치시" else parent["name"]
        parent_city = parent.get("parentCity", "")

        emd_name = raw_name.strip()
        if c5 == "37310" and emd_name == "고로면":
            emd_name = "삼국유사면"

        full_name = (
            f"{sido} {emd_name}"
            if sigungu == sido
            else f"{sido} {sigungu} {emd_name}"
        )
        label_pos = ring_centroid(largest)

        if sido_code not in buckets:
            buckets[sido_code] = {
                "sido": sido,
                "min_lon": 999.0,
                "min_lat": 999.0,
                "max_lon": -999.0,
                "max_lat": -999.0,
                "features": [],
            }
        b = buckets[sido_code]
        for r in rings:
            rmin_x, rmin_y, rmax_x, rmax_y = ring_bbox(r)
            b["min_lon"] = min(b["min_lon"], rmin_x)
            b["min_lat"] = min(b["min_lat"], rmin_y)
            b["max_lon"] = max(b["max_lon"], rmax_x)
            b["max_lat"] = max(b["max_lat"], rmax_y)

        b["features"].append(
            {
                "code": code,
                "sido": sido,
                "sigungu": sigungu,
                "name": emd_name,
                "parentCity": parent_city,
                "fullName": full_name,
                "labelPos": label_pos,
                "rings": rings,
            }
        )

    out = {}
    for sido_code, b in buckets.items():
        b["features"].sort(key=lambda f: f["code"])
        out[sido_code] = {
            "level": "emd",
            "sido": b["sido"],
            "bbox": [
                round(b["min_lon"], 3),
                round(b["min_lat"], 3),
                round(b["max_lon"], 3),
                round(b["max_lat"], 3),
            ],
            "features": b["features"],
        }
    return out


def main():
    script_dir = os.path.dirname(os.path.abspath(__file__))
    out_dir = os.path.normpath(os.path.join(script_dir, "..", "assets", "maps"))
    emd_dir = os.path.join(out_dir, "emd")
    os.makedirs(out_dir, exist_ok=True)
    os.makedirs(emd_dir, exist_ok=True)

    print("Downloading provinces GeoJSON...")
    prov_raw = fetch_json(PROVINCES_URL)
    sido_data = build_dataset(prov_raw, "sido", tol=0.008, min_span=0.03)
    sido_path = os.path.join(out_dir, "korea_sido.json")
    with open(sido_path, "w", encoding="utf-8") as f:
        json.dump(sido_data, f, ensure_ascii=False, separators=(",", ":"))
    print(
        f"Wrote {sido_path}: {os.path.getsize(sido_path):,} bytes, "
        f"{len(sido_data['features'])} features"
    )

    print("Downloading municipalities GeoJSON...")
    muni_raw = fetch_json(MUNICIPALITIES_URL)
    sigungu_data = build_dataset(muni_raw, "sigungu", tol=0.005, min_span=0.025)
    sigungu_path = os.path.join(out_dir, "korea_sigungu.json")
    with open(sigungu_path, "w", encoding="utf-8") as f:
        json.dump(sigungu_data, f, ensure_ascii=False, separators=(",", ":"))
    print(
        f"Wrote {sigungu_path}: {os.path.getsize(sigungu_path):,} bytes, "
        f"{len(sigungu_data['features'])} features"
    )

    print("Downloading submunicipalities (읍·면·동) GeoJSON...")
    emd_raw = fetch_json(SUBMUNICIPALITIES_URL)
    emd_buckets = build_emd_by_sido(
        emd_raw, sigungu_data["features"], tol=0.0018, min_span=0.008
    )
    total_emd_bytes = 0
    total_emd_features = 0
    for sido_code in sorted(emd_buckets.keys()):
        ds = emd_buckets[sido_code]
        p = os.path.join(emd_dir, f"{sido_code}.json")
        with open(p, "w", encoding="utf-8") as f:
            json.dump(ds, f, ensure_ascii=False, separators=(",", ":"))
        sz = os.path.getsize(p)
        total_emd_bytes += sz
        total_emd_features += len(ds["features"])
    print(
        f"Wrote {len(emd_buckets)} emd files under {emd_dir}: "
        f"{total_emd_bytes:,} bytes total, {total_emd_features} features"
    )


if __name__ == "__main__":
    main()
