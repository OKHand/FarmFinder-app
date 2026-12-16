#!/usr/bin/env python3
"""Build compact gzipped Korean crop production statistics snapshots from agrion.kr.

Two-phase workflow (ideal for matrix parallelism on public GitHub Actions):
  1) crawl:  python3 tool/build_production_stats_snapshot.py crawl --sido-codes 51,36 --out-dir /tmp/shards
  2) merge:  python3 tool/build_production_stats_snapshot.py merge --shards-dir /tmp/shards --out-dir assets/stats

Output layout (loaded directly by Flutter ProductionStatsSnapshotRepository):
  assets/stats/meta.json
  assets/stats/sido_sigungu.json.gz
  assets/stats/emd/<sgis_sido_code>.json.gz   (11.json.gz .. 39.json.gz)
"""

from __future__ import annotations

import argparse
import concurrent.futures
import datetime as dt
import glob
import gzip
import html
import http.client
import io
import json
import os
import pathlib
import re
import sys
import threading
import time
import urllib.parse
import zipfile
from typing import Any

AGRION_HOST = 'www.agrion.kr'
BJDNG_PATH = '/portal/fsa/bdp/selectBjdngSearch.do'
EXCEL_PATH = '/portal/fsa/bdp/excelDownload.do'
USER_AGENT = (
    'Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 '
    '(KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36'
)

# Maps agrion.kr 2-digit sido code -> canonical Korean sido name
AGRION_SIDO_NAME = {
    '11': '서울특별시',
    '12': '전남광주통합특별시',  # Split below into 전라남도 (22) & 광주광역시 (5)
    '26': '부산광역시',
    '27': '대구광역시',
    '28': '인천광역시',
    '30': '대전광역시',
    '31': '울산광역시',
    '36': '세종특별자치시',
    '41': '경기도',
    '43': '충청북도',
    '44': '충청남도',
    '47': '경상북도',
    '48': '경상남도',
    '50': '제주특별자치도',
    '51': '강원특별자치도',
    '52': '전북특별자치도',
}

# Maps canonical sido name -> SGIS 2-digit map code used in assets/maps/emd/<code>.json
SIDO_TO_SGIS = {
    '서울특별시': '11',
    '부산광역시': '21',
    '대구광역시': '22',
    '인천광역시': '23',
    '광주광역시': '24',
    '대전광역시': '25',
    '울산광역시': '26',
    '세종특별자치시': '29',
    '경기도': '31',
    '강원특별자치도': '32',
    '충청북도': '33',
    '충청남도': '34',
    '전북특별자치도': '35',
    '전라남도': '36',
    '경상북도': '37',
    '경상남도': '38',
    '제주특별자치도': '39',
}

# 2026 전남광주통합특별시(12xxx) -> agrion.kr 2021~2025 Excel DB pre-merger prefixes (46xxx / 29xxx)
LEGACY_SGG_PREFIX_MAP = {
    '12110': '46110',  # 목포시
    '12130': '46130',  # 여수시
    '12150': '46150',  # 순천시
    '12170': '46170',  # 나주시
    '12190': '46230',  # 광양시
    '12210': '29110',  # 광주 동구
    '12240': '29140',  # 광주 서구
    '12270': '29155',  # 광주 남구
    '12300': '29170',  # 광주 북구
    '12330': '29200',  # 광주 광산구
    '12710': '46710',  # 담양군
    '12720': '46720',  # 곡성군
    '12730': '46730',  # 구례군
    '12740': '46770',  # 고흥군
    '12750': '46780',  # 보성군
    '12760': '46790',  # 화순군
    '12770': '46800',  # 장흥군
    '12780': '46810',  # 강진군
    '12790': '46820',  # 해남군
    '12800': '46830',  # 영암군
    '12810': '46840',  # 무안군
    '12820': '46860',  # 함평군
    '12830': '46870',  # 영광군
    '12840': '46880',  # 장성군
    '12850': '46890',  # 완도군
    '12860': '46900',  # 진도군
    '12870': '46910',  # 신안군
}

GWANGJU_12_SGGS = {'12210', '12240', '12270', '12300', '12330'}

# Multi-gu cities where korea_sigungu.json keeps individual 구 polygons (with a space)
MULTI_GU_CITIES = (
    '수원시', '성남시', '안양시', '안산시', '고양시', '용인시',
    '청주시', '천안시', '전주시', '포항시', '창원시',
)

ROW_RE = re.compile(r'<row\b[^>]*>(.*?)</row>', re.S)
CELL_RE = re.compile(r'<c\b([^>]*)>(.*?)</c>', re.S)
REF_RE = re.compile(r'\br="([A-Z]+)\d+"')
TYPE_RE = re.compile(r'\bt="([^"]+)"')
T_RE = re.compile(r'<t\b[^>]*>(.*?)</t>', re.S)
V_RE = re.compile(r'<v>(.*?)</v>', re.S)
SI_RE = re.compile(r'<si\b[^>]*>(.*?)</si>', re.S)


def normalize_sido_sigungu(agrion_sido_code: str, sgg_code: str, raw_sgg_name: str) -> tuple[str, str]:
    """Return canonical (sido, sigungu) matching korea_sigungu.json & assets/maps/emd/*.json."""
    if agrion_sido_code == '12':
        sido = '광주광역시' if sgg_code in GWANGJU_12_SGGS else '전라남도'
    else:
        sido = AGRION_SIDO_NAME.get(agrion_sido_code, '')

    sgg = re.sub(r'\s+', ' ', raw_sgg_name or '').strip()
    if sido == '세종특별자치시':
        return sido, '세종특별자치시'

    # 경기도 부천시: korea_sigungu.json uses single '부천시' polygon
    if sido == '경기도' and sgg.startswith('부천시'):
        return sido, '부천시'

    # 인천광역시 2026 행정체제 개편 -> 지도 폴리곤(중구/동구/서구) 호환
    if sido == '인천광역시':
        if sgg in ('영종구', '제물포구'):
            return sido, '중구'
        if sgg in ('서해구', '검단구'):
            return sido, '서구'
        if sgg == '남구':
            return sido, '미추홀구'

    tight = sgg.replace(' ', '')
    for city in MULTI_GU_CITIES:
        if tight.startswith(city) and len(tight) > len(city):
            return sido, f'{city} {tight[len(city):]}'

    return sido, sgg


def parse_sheet_rows(xml_text: str, shared_strings: list[str]) -> list[list[str]]:
    rows: list[list[str]] = []
    for rm in ROW_RE.finditer(xml_text):
        vals: list[str] = []
        for cm in CELL_RE.finditer(rm.group(1)):
            attrs, body = cm.group(1), cm.group(2)
            col_idx = len(vals)
            ref_m = REF_RE.search(attrs)
            if ref_m:
                idx = 0
                for ch in ref_m.group(1):
                    idx = idx * 26 + (ord(ch) - 64)
                col_idx = idx - 1
            type_m = TYPE_RE.search(attrs)
            c_type = type_m.group(1) if type_m else ''
            val = ''
            if c_type == 'inlineStr':
                val = ''.join(html.unescape(tm.group(1)) for tm in T_RE.finditer(body))
            else:
                vm = V_RE.search(body)
                if vm:
                    raw_v = html.unescape(vm.group(1))
                    if c_type == 's' and raw_v.isdigit() and int(raw_v) < len(shared_strings):
                        val = shared_strings[int(raw_v)]
                    else:
                        val = raw_v
            while len(vals) < col_idx:
                vals.append('')
            vals.append(val)
        if vals:
            rows.append(vals)
    return rows


def parse_xlsx_bytes(data: bytes) -> tuple[str, str, list[tuple[str, float, float]]] | None:
    if not data or data[:4] != b'PK\x03\x04':
        return None
    try:
        with zipfile.ZipFile(io.BytesIO(data)) as zf:
            names = set(zf.namelist())
            shared_strings: list[str] = []
            if 'xl/sharedStrings.xml' in names:
                ss_xml = zf.read('xl/sharedStrings.xml').decode('utf-8', errors='replace')
                for sm in SI_RE.finditer(ss_xml):
                    shared_strings.append(''.join(html.unescape(tm.group(1)) for tm in T_RE.finditer(sm.group(1))))

            years: list[str] = []
            if 'xl/worksheets/sheet1.xml' in names:
                s1 = zf.read('xl/worksheets/sheet1.xml').decode('utf-8', errors='replace')
                for row in parse_sheet_rows(s1, shared_strings)[1:]:
                    y = (row[0] if row else '').strip()[:4]
                    if re.fullmatch(r'20\d{2}', y):
                        years.append(y)
            years.sort()
            latest_year = years[-1] if years else '2025'
            prev_year = years[-2] if len(years) >= 2 else '2024'

            if 'xl/worksheets/sheet3.xml' not in names:
                return None
            s3 = zf.read('xl/worksheets/sheet3.xml').decode('utf-8', errors='replace')
            crops: list[tuple[str, float, float]] = []
            for row in parse_sheet_rows(s3, shared_strings)[1:]:
                if len(row) < 2:
                    continue
                crop_nm = (row[0] or '').strip()
                if not crop_nm:
                    continue
                try:
                    latest_val = float((row[-1] or '0').replace(',', '').strip() or 0.0)
                except ValueError:
                    latest_val = 0.0
                try:
                    prev_val = float((row[-2] or '0').replace(',', '').strip() or 0.0) if len(row) >= 3 else 0.0
                except ValueError:
                    prev_val = 0.0
                if latest_val <= 0.0 and prev_val <= 0.0:
                    continue
                crops.append((crop_nm, round(latest_val, 3), round(prev_val, 3)))
            return latest_year, prev_year, crops
    except Exception:
        return None


class AgrionClient:
    """Thread-local HTTP/1.1 Keep-Alive client with polite retry & backoff."""

    def __init__(self, delay_sec: float = 0.08, timeout: float = 20.0):
        self.delay_sec = delay_sec
        self.timeout = timeout
        self._local = threading.local()

    def _conn(self) -> http.client.HTTPSConnection:
        conn = getattr(self._local, 'conn', None)
        if conn is None:
            conn = http.client.HTTPSConnection(AGRION_HOST, timeout=self.timeout)
            self._local.conn = conn
        return conn

    def _reset(self) -> None:
        conn = getattr(self._local, 'conn', None)
        if conn is not None:
            try:
                conn.close()
            except Exception:
                pass
            self._local.conn = None

    def _post(self, path: str, body: bytes, content_type: str, extra_headers: dict[str, str] | None = None) -> tuple[int, bytes]:
        headers = {
            'User-Agent': USER_AGENT,
            'Content-Type': content_type,
            'Connection': 'keep-alive',
        }
        if extra_headers:
            headers.update(extra_headers)

        last_err: Exception | None = None
        for attempt in range(4):
            if self.delay_sec > 0:
                time.sleep(self.delay_sec)
            try:
                conn = self._conn()
                conn.request('POST', path, body=body, headers=headers)
                resp = conn.getresponse()
                payload = resp.read()
                status = resp.status
                if resp.will_close:
                    self._reset()
                if status == 200:
                    return status, payload
                last_err = RuntimeError(f'HTTP {status}')
            except Exception as err:
                last_err = err
                self._reset()
            time.sleep(min(8.0, 0.8 * (2 ** attempt)))
        raise RuntimeError(f'POST {path} failed after retries: {last_err}')

    def post_bjdng(self, params: dict[str, str]) -> list[dict[str, Any]]:
        body = urllib.parse.urlencode(params).encode('utf-8')
        _, raw = self._post(
            BJDNG_PATH,
            body,
            'application/x-www-form-urlencoded',
            {'X-Requested-With': 'XMLHttpRequest', 'Accept': 'application/json, text/plain, */*'},
        )
        parsed = json.loads(raw.decode('utf-8', errors='replace') or '{}')
        lst = parsed.get('returnBjdngList')
        if not isinstance(lst, list):
            lst = ((parsed.get('modelAndView') or {}).get('model') or {}).get('returnBjdngList') or []
        return lst if isinstance(lst, list) else []

    def fetch_excel(self, pnu_cd: str) -> bytes:
        body = json.dumps({'pnuCd': pnu_cd}).encode('utf-8')
        _, raw = self._post(EXCEL_PATH, body, 'application/json')
        return raw


def candidate_pnu_codes(sgg_code: str, emd_code: str) -> list[str]:
    """Return ordered pnuCd candidates to query for excelDownload.do."""
    if len(emd_code) >= 8:
        legacy = LEGACY_SGG_PREFIX_MAP.get(emd_code[:5])
        if legacy:
            return [legacy + emd_code[5:], emd_code]
        # 2026 인천 중구/동구/서구 개편 시 구코드 폴백
        if sgg_code in ('28125', '28155'):
            return [emd_code, '28110' + emd_code[5:], '28140' + emd_code[5:]]
        if sgg_code in ('28275', '28290'):
            return [emd_code, '28260' + emd_code[5:]]
    return [emd_code]


def crawl_sido(client: AgrionClient, agrion_sido_code: str, workers: int) -> dict[str, Any]:
    t0 = time.time()
    sggs = client.post_bjdng({'gb': 'sgg', 'searchBjdngcd': agrion_sido_code})
    if not sggs and agrion_sido_code == '36':
        sggs = [{'bjdngcd': '36110', 'bjdngNm': '세종특별자치시'}]

    tasks: list[tuple[str, str, str, str]] = []
    for sg in sggs:
        sgg_code = str(sg.get('bjdngcd') or '').strip()
        sgg_name = str(sg.get('bjdngNm') or '').strip()
        if not sgg_code or not sgg_name:
            continue
        emds = client.post_bjdng({'gb': 'emd', 'searchBjdngcd': sgg_code})
        for emd in emds:
            emd_code = str(emd.get('bjdngcd') or '').strip()
            emd_name = str(emd.get('bjdngNm') or '').strip()
            if emd_code and emd_name:
                tasks.append((sgg_code, sgg_name, emd_code, emd_name))

    print(
        f'[{agrion_sido_code} {AGRION_SIDO_NAME.get(agrion_sido_code, "")}] '
        f'sggs={len(sggs)}, bjdng={len(tasks)} — fetching...',
        flush=True,
    )

    records: list[dict[str, Any]] = []
    latest_year = ''
    prev_year = ''
    ok_count = 0
    empty_count = 0
    err_count = 0

    def fetch_one(task: tuple[str, str, str, str]) -> dict[str, Any] | None:
        sgg_code, sgg_name, emd_code, emd_name = task
        parsed = None
        had_net_err = False
        for pnu in candidate_pnu_codes(sgg_code, emd_code):
            try:
                raw = client.fetch_excel(pnu)
            except Exception:
                had_net_err = True
                continue
            parsed = parse_xlsx_bytes(raw)
            if parsed is not None:
                break
        if parsed is None:
            return {'_status': 'err' if had_net_err else 'empty'}
        ly, py, crops = parsed
        sido, sigungu = normalize_sido_sigungu(agrion_sido_code, sgg_code, sgg_name)
        clean_emd = re.sub(r'\s+', '', emd_name).strip()
        if sigungu == '군위군' and clean_emd == '고로면':
            clean_emd = '삼국유사면'
        return {
            '_status': 'ok',
            'sido': sido,
            'sigungu': sigungu,
            'emd': clean_emd,
            'latestYear': ly,
            'prevYear': py,
            'crops': crops,
        }

    with concurrent.futures.ThreadPoolExecutor(max_workers=max(1, workers)) as pool:
        for res in pool.map(fetch_one, tasks):
            if not res:
                continue
            st = res.get('_status')
            if st == 'ok':
                ok_count += 1
                if res['latestYear'] and (not latest_year or res['latestYear'] > latest_year):
                    latest_year = res['latestYear']
                if res['prevYear'] and (not prev_year or res['prevYear'] > prev_year):
                    prev_year = res['prevYear']
                if res['crops']:
                    records.append({
                        'sido': res['sido'],
                        'sigungu': res['sigungu'],
                        'emd': res['emd'],
                        'crops': res['crops'],
                    })
            elif st == 'empty':
                empty_count += 1
            else:
                err_count += 1

    elapsed = time.time() - t0
    print(
        f'[{agrion_sido_code} {AGRION_SIDO_NAME.get(agrion_sido_code, "")}] '
        f'done in {elapsed:.1f}s — ok={ok_count}, with_crops={len(records)}, empty={empty_count}, err={err_count}',
        flush=True,
    )
    return {
        'agrionSidoCode': agrion_sido_code,
        'latestYear': latest_year or '2025',
        'prevYear': prev_year or '2024',
        'okCount': ok_count,
        'emptyCount': empty_count,
        'errCount': err_count,
        'records': records,
    }


def cmd_crawl(args: argparse.Namespace) -> int:
    out_dir = pathlib.Path(args.out_dir)
    out_dir.mkdir(parents=True, exist_ok=True)
    codes = [c.strip() for c in args.sido_codes.split(',') if c.strip()]
    if not codes:
        codes = list(AGRION_SIDO_NAME.keys())

    client = AgrionClient(delay_sec=args.delay, timeout=args.timeout)
    for code in codes:
        if code not in AGRION_SIDO_NAME:
            print(f'Unknown agrion sido code: {code}', file=sys.stderr)
            return 1
        shard_path = out_dir / f'shard_{code}.json'
        if args.resume and shard_path.exists():
            print(f'[{code}] resuming — already exists at {shard_path}', flush=True)
            continue
        shard = crawl_sido(client, code, workers=args.workers)
        shard_path.write_text(json.dumps(shard, ensure_ascii=False), encoding='utf-8')
    return 0


def cmd_merge(args: argparse.Namespace) -> int:
    shards_dir = pathlib.Path(args.shards_dir)
    out_dir = pathlib.Path(args.out_dir)
    emd_out_dir = out_dir / 'emd'
    emd_out_dir.mkdir(parents=True, exist_ok=True)

    shard_files = sorted(glob.glob(str(shards_dir / '**' / 'shard_*.json'), recursive=True))
    if not shard_files:
        print(f'No shard_*.json files found under {shards_dir}', file=sys.stderr)
        return 1

    latest_year = ''
    prev_year = ''
    # Nested accumulators: [latestHa, prevHa]
    sido_acc: dict[str, dict[str, list[float]]] = {}
    sigungu_acc: dict[str, dict[str, list[float]]] = {}
    # emd_acc[sgis_code][sg_key][emd_name][crop_nm] = [latestHa, prevHa]
    emd_acc: dict[str, dict[str, dict[str, dict[str, list[float]]]]] = {}
    crop_national_total: dict[str, float] = {}

    total_records = 0
    for sf in shard_files:
        shard = json.loads(pathlib.Path(sf).read_text(encoding='utf-8'))
        ly = str(shard.get('latestYear') or '')
        py = str(shard.get('prevYear') or '')
        if ly and (not latest_year or ly > latest_year):
            latest_year = ly
        if py and (not prev_year or py > prev_year):
            prev_year = py

        for rec in shard.get('records', []):
            sido = str(rec.get('sido') or '').strip()
            sigungu = str(rec.get('sigungu') or '').strip()
            emd = str(rec.get('emd') or '').strip()
            if not sido or not emd:
                continue
            sgis = SIDO_TO_SGIS.get(sido)
            if not sgis:
                continue
            sg_key = sido if (not sigungu or sigungu == sido) else f'{sido} {sigungu}'
            total_records += 1

            s_map = sido_acc.setdefault(sido, {})
            sg_map = sigungu_acc.setdefault(sg_key, {})
            e_map = emd_acc.setdefault(sgis, {}).setdefault(sg_key, {}).setdefault(emd, {})

            for item in rec.get('crops', []):
                if not isinstance(item, list) or len(item) < 3:
                    continue
                crop_nm = str(item[0]).strip()
                v_cur = float(item[1] or 0.0)
                v_prev = float(item[2] or 0.0)
                if not crop_nm or (v_cur <= 0.0 and v_prev <= 0.0):
                    continue

                crop_national_total[crop_nm] = crop_national_total.get(crop_nm, 0.0) + v_cur

                for target in (s_map, sg_map, e_map):
                    bucket = target.get(crop_nm)
                    if bucket is None:
                        target[crop_nm] = [v_cur, v_prev]
                    else:
                        bucket[0] += v_cur
                        bucket[1] += v_prev

    if len(sido_acc) < args.min_sidos or total_records < args.min_emds:
        print(
            f'Snapshot validation FAILED: sidos={len(sido_acc)} (min {args.min_sidos}), '
            f'emd_records={total_records} (min {args.min_emds})',
            file=sys.stderr,
        )
        return 1

    # Global crop vocabulary ordered by national total area descending
    crops_vocab = sorted(
        crop_national_total.keys(),
        key=lambda c: (-crop_national_total[c], c),
    )
    crop_to_id = {c: idx for idx, c in enumerate(crops_vocab)}

    def pack_crop_map(cmap: dict[str, list[float]], decimals: int, min_ha: float) -> list[list[Any]]:
        rows: list[list[Any]] = []
        for c_nm, (v_cur, v_prev) in cmap.items():
            rc = round(v_cur, decimals)
            rp = round(v_prev, decimals)
            if rc < min_ha and rp < min_ha:
                continue
            rows.append([crop_to_id[c_nm], rc, rp])
        rows.sort(key=lambda r: (-r[1], r[0]))
        return rows

    sido_packed = {sido: pack_crop_map(cmap, 1, 0.1) for sido, cmap in sorted(sido_acc.items())}
    sigungu_packed = {sg: pack_crop_map(cmap, 1, 0.1) for sg, cmap in sorted(sigungu_acc.items())}

    ss_bytes = gzip.compress(
        json.dumps({'sido': sido_packed, 'sigungu': sigungu_packed}, ensure_ascii=False, separators=(',', ':')).encode('utf-8'),
        compresslevel=9,
        mtime=0,
    )
    (out_dir / 'sido_sigungu.json.gz').write_bytes(ss_bytes)

    total_emd_bytes = 0
    written_emd_files = 0
    for sgis, sg_dict in sorted(emd_acc.items()):
        packed_sido: dict[str, dict[str, list[list[Any]]]] = {}
        for sg_key, emd_dict in sorted(sg_dict.items()):
            packed_sg: dict[str, list[list[Any]]] = {}
            for emd_nm, cmap in sorted(emd_dict.items()):
                packed_rows = pack_crop_map(cmap, 2, 0.05)
                if packed_rows:
                    packed_sg[emd_nm] = packed_rows
            if packed_sg:
                packed_sido[sg_key] = packed_sg
        gz_bytes = gzip.compress(
            json.dumps(packed_sido, ensure_ascii=False, separators=(',', ':')).encode('utf-8'),
            compresslevel=9,
            mtime=0,
        )
        (emd_out_dir / f'{sgis}.json.gz').write_bytes(gz_bytes)
        total_emd_bytes += len(gz_bytes)
        written_emd_files += 1

    meta = {
        'schema': 1,
        'source': 'AGRION_BDP',
        'sourceName': '농업경영체 등록정보 통계(농업ON 스냅샷)',
        'year': latest_year or '2025',
        'compareYear': prev_year or '2024',
        'generatedAt': dt.datetime.now(dt.timezone.utc).strftime('%Y-%m-%dT%H:%M:%SZ'),
        'sidoCount': len(sido_packed),
        'sigunguCount': len(sigungu_packed),
        'emdCount': total_records,
        'cropCount': len(crops_vocab),
        'crops': crops_vocab,
    }
    meta_bytes = json.dumps(meta, ensure_ascii=False, separators=(',', ':')).encode('utf-8')
    (out_dir / 'meta.json').write_bytes(meta_bytes)

    print(
        f'Merged snapshot successfully:\n'
        f'  year={meta["year"]} (compare={meta["compareYear"]})\n'
        f'  sidos={meta["sidoCount"]}, sigungus={meta["sigunguCount"]}, emds={meta["emdCount"]}, crops={meta["cropCount"]}\n'
        f'  meta.json={len(meta_bytes):,} B, sido_sigungu.json.gz={len(ss_bytes):,} B, '
        f'emd/*.json.gz ({written_emd_files} files)={total_emd_bytes:,} B '
        f'(TOTAL={(len(meta_bytes) + len(ss_bytes) + total_emd_bytes) / 1024:.1f} KB)',
        flush=True,
    )

    for probe in ('대파', '고추', '배추', '양파', '마늘'):
        if probe in crop_to_id:
            cid = crop_to_id[probe]
            top_sg = []
            for sg_key, rows in sigungu_packed.items():
                for r in rows:
                    if r[0] == cid:
                        top_sg.append((r[1], sg_key))
                        break
            top_sg.sort(reverse=True)
            print(f'  [{probe}] top 5 sigungu: ' + ', '.join(f'{k} {v}ha' for v, k in top_sg[:5]), flush=True)

    return 0


def main() -> int:
    parser = argparse.ArgumentParser(description='Build FarmFinder production stats snapshots from agrion.kr')
    sub = parser.add_subparsers(dest='cmd', required=True)

    p_crawl = sub.add_parser('crawl', help='Crawl agrion.kr for one or more sido codes into shard JSON files')
    p_crawl.add_argument('--sido-codes', default='', help='Comma-separated agrion sido codes (empty = all 16)')
    p_crawl.add_argument('--out-dir', required=True, help='Output directory for shard_*.json files')
    p_crawl.add_argument('--workers', type=int, default=2, help='Concurrent keep-alive workers per runner')
    p_crawl.add_argument('--delay', type=float, default=0.08, help='Polite delay between requests per worker (sec)')
    p_crawl.add_argument('--timeout', type=float, default=20.0, help='Per-request socket timeout (sec)')
    p_crawl.add_argument('--resume', action='store_true', help='Skip sido shards that already exist')
    p_crawl.set_defaults(func=cmd_crawl)

    p_merge = sub.add_parser('merge', help='Merge crawled shard JSON files into gzipped Flutter assets')
    p_merge.add_argument('--shards-dir', required=True, help='Directory containing shard_*.json files')
    p_merge.add_argument('--out-dir', required=True, help='Target assets/stats directory')
    p_merge.add_argument('--min-sidos', type=int, default=15, help='Minimum sidos required to accept snapshot')
    p_merge.add_argument('--min-emds', type=int, default=1200, help='Minimum emds with crops required to accept snapshot')
    p_merge.set_defaults(func=cmd_merge)

    args = parser.parse_args()
    return args.func(args)


if __name__ == '__main__':
    raise SystemExit(main())
