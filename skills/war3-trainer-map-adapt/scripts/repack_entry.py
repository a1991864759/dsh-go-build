#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""Replace the PyInstaller onefile 'entry' code object in a CArchive exe.

Tested on PyInstaller 6.x Windows onefile binaries with the MEI cookie at EOF
(88 bytes) and TOC immediately before the cookie.

IMPORTANT: run this script with the SAME Python major.minor as the target exe
(e.g. cookie pyver=310 -> Python 3.10), because marshal code-object format is
version-specific.

Usage:
    python repack_entry.py --src original.exe --out adapted.exe --entry entry.py
"""
import argparse
import hashlib
import marshal
import os
import struct
import sys
import zlib

MAGIC = b'MEI\014\013\012\013\016'


def parse_cookie(d):
    pos = d.rfind(MAGIC)
    if pos < 0:
        raise SystemExit('MEI cookie not found')
    if pos + 88 != len(d):
        raise SystemExit('cookie is not at EOF (tail %d bytes); unsupported layout' % (len(d) - pos - 88))
    magic, pkg_len, toc_off, toc_len, pyver, pylib = struct.unpack('!8sIIII64s', d[pos:pos + 88])
    start = pos + 88 - pkg_len
    if start < 0 or start + pkg_len != pos + 88:
        raise SystemExit('bad archive start/pkg_len')
    if start + toc_off + toc_len != pos:
        raise SystemExit('toc_end != cookie_pos')
    return {'cookie_pos': pos, 'pkg_len': pkg_len, 'toc_off': toc_off, 'toc_len': toc_len,
            'pyver': pyver, 'pylib_raw': d[pos + 24:pos + 88], 'start': start}


def parse_toc(d, ck):
    toc_start = ck['start'] + ck['toc_off']
    toc_end = toc_start + ck['toc_len']
    p = toc_start
    recs = []
    while p < toc_end:
        rec_start = p
        elen, dataoff, csize, usize, cflag, tc = struct.unpack('!IIIIBB', d[p:p + 18])
        if elen < 18 or rec_start + elen > toc_end:
            raise SystemExit('bad toc entry at %x' % p)
        name_raw = d[rec_start + 18:rec_start + elen]
        name = name_raw[:-1].split(b'\0')[0] if name_raw.endswith(b'\0') else name_raw.split(b'\0')[0]
        recs.append({'rec_start': rec_start, 'elen': elen, 'name': name, 'name_raw': name_raw,
                     'dataoff': dataoff, 'csize': csize, 'usize': usize, 'cflag': cflag, 'tc': tc})
        p = rec_start + elen
    if p != toc_end:
        raise SystemExit('toc parse did not end on boundary')
    return toc_start, toc_end, recs


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--src', required=True)
    ap.add_argument('--out', required=True)
    ap.add_argument('--entry', required=True, help='Python source for new entry')
    ap.add_argument('--entry-name', default='entry')
    args = ap.parse_args()

    with open(args.src, 'rb') as f:
        d = f.read()
    print('src:', args.src, len(d), hashlib.sha256(d).hexdigest())
    ck = parse_cookie(d)
    want = ck['pyver']
    have = sys.version_info.major * 100 + sys.version_info.minor
    if have != want:
        raise SystemExit('Python version mismatch: exe wants pyver=%d, running %d.%d' %
                         (want, sys.version_info.major, sys.version_info.minor))
    print('archive: start=0x%x pkg_len=0x%x toc_off=0x%x toc_len=0x%x pyver=%d' %
          (ck['start'], ck['pkg_len'], ck['toc_off'], ck['toc_len'], ck['pyver']))
    toc_start, toc_end, recs = parse_toc(d, ck)
    print('toc entries:', len(recs))

    ent_name = args.entry_name.encode()
    entries = [r for r in recs if r['name'] == ent_name]
    if len(entries) != 1:
        raise SystemExit('%s records found: %d' % (args.entry_name, len(entries)))
    ent = entries[0]
    old_blob = d[ck['start'] + ent['dataoff']:ck['start'] + ent['dataoff'] + ent['csize']]
    old_raw = zlib.decompress(old_blob)
    co_old = marshal.loads(old_raw)
    filename = getattr(co_old, 'co_filename', 'entry.py') or 'entry.py'
    print('old entry: off=0x%x csize=%d usize=%d names=%r file=%r' %
          (ent['dataoff'], ent['csize'], ent['usize'], getattr(co_old, 'co_names', None), filename))

    with open(args.entry, 'r', encoding='utf-8') as f:
        src = f.read()
    co = compile(src, filename, 'exec')
    raw = marshal.dumps(co)
    blob = zlib.compress(raw, 9)
    print('new entry: raw=%d compressed=%d' % (len(raw), len(blob)))

    new_dataoff = ck['toc_off']  # insert new entry blob immediately before old TOC
    new_rec = struct.pack('!IIIIBB', ent['elen'], new_dataoff, len(blob), len(raw), 1, ent['tc']) + ent['name_raw']
    if len(new_rec) != ent['elen']:
        raise SystemExit('record length changed')
    new_toc = bytearray(d[toc_start:toc_end])
    rel = ent['rec_start'] - toc_start
    new_toc[rel:rel + ent['elen']] = new_rec

    new_toc_off = ck['toc_off'] + len(blob)
    new_toc_len = len(new_toc)
    new_pkg_len = new_toc_off + new_toc_len + 88
    new_cookie = struct.pack('!8sIIII64s', MAGIC, new_pkg_len, new_toc_off, new_toc_len,
                             ck['pyver'], ck['pylib_raw'])
    data_area = d[ck['start']:ck['start'] + ck['toc_off']]
    new_file = d[:ck['start']] + data_area + blob + bytes(new_toc) + new_cookie
    if len(new_file) != ck['start'] + new_pkg_len:
        raise SystemExit('size mismatch')

    if os.path.exists(args.out):
        os.remove(args.out)
    with open(args.out, 'wb') as f:
        f.write(new_file)
    print('wrote:', args.out, len(new_file), hashlib.sha256(new_file).hexdigest())

    nd = open(args.out, 'rb').read()
    nck = parse_cookie(nd)
    ntoc_start, ntoc_end, nrecs = parse_toc(nd, nck)
    nent = [r for r in nrecs if r['name'] == ent_name]
    if len(nent) != 1:
        raise SystemExit('verify: entry count')
    ne = nent[0]
    nr = zlib.decompress(nd[nck['start'] + ne['dataoff']:nck['start'] + ne['dataoff'] + ne['csize']])
    if len(nr) != ne['usize']:
        raise SystemExit('verify: usize mismatch')
    nco = marshal.loads(nr)
    print('verify: entry off=0x%x csize=%d names=%r' % (ne['dataoff'], ne['csize'], nco.co_names))

    def sig(r):
        return (r['elen'], r['name'], r['dataoff'], r['csize'], r['usize'], r['cflag'], r['tc'])
    if sorted(sig(r) for r in recs if r is not ent) != sorted(sig(r) for r in nrecs if r['name'] != ent_name):
        raise SystemExit('verify: non-entry toc changed')
    print('verify: OK')


if __name__ == '__main__':
    main()
