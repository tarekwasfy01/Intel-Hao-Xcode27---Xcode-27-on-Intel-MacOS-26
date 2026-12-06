#!/usr/bin/env python3
''
import struct, sys, os
MH_MAGIC_64, LC_SEGMENT_64, LC_SYMTAB = 0xFEEDFACF, 0x19, 0x2
LC_DYLD_INFO, LC_DYLD_INFO_ONLY = 0x22, 0x80000022


def uleb(b, p):
    r = s = 0
    while True:
        c = b[p]; p += 1; r |= (c & 0x7f) << s; s += 7
        if not c & 0x80: return r, p


def classic_rebase_slots(b, segs, off, size):
    ''
    out, p, end, seg, addr, typ = [], off, off + size, None, 0, 1
    def put():
        if typ != 1: raise SystemExit(f'rebase type {typ} is not a plain pointer')
        out.append(segs[seg][1] + addr)
    while p < end:
        op, imm = b[p] & 0xF0, b[p] & 0x0F; p += 1
        if op == 0x00: break
        elif op == 0x10: typ = imm
        elif op == 0x20: seg = imm; addr, p = uleb(b, p)
        elif op == 0x30: v, p = uleb(b, p); addr = (addr + v) & (2**64 - 1)
        elif op == 0x40: addr += imm * 8
        elif op == 0x50:
            for _ in range(imm): put(); addr += 8
        elif op == 0x60:
            n, p = uleb(b, p)
            for _ in range(n): put(); addr += 8
        elif op == 0x70: put(); v, p = uleb(b, p); addr += 8 + v
        elif op == 0x80:
            n, p = uleb(b, p); k, p = uleb(b, p)
            for _ in range(n): put(); addr += 8 + k
        else: raise SystemExit(f'unknown rebase opcode {op:#x}')
    return out

LC_DYLD_CHAINED_FIXUPS = 0x80000034


def chained_absolute_rebases(b, segs, dataoff, base):
    ''
    starts = dataoff + struct.unpack_from('<I', b, dataoff + 4)[0]
    nslid = 0
    for i in range(struct.unpack_from('<I', b, starts)[0]):
        so = struct.unpack_from('<I', b, starts + 4 + 4 * i)[0]
        if not so: continue
        s = starts + so
        page_size, fmt = struct.unpack_from('<HH', b, s + 4)
        npages = struct.unpack_from('<H', b, s + 20)[0]
        if fmt in (6, 9, 12): continue
        if fmt not in (1, 2): raise SystemExit(f'chained pointer format {fmt} in segment {i} is not handled')
        stride = 8 if fmt == 1 else 4
        for pg in range(npages):
            start = struct.unpack_from('<H', b, s + 22 + 2 * pg)[0]
            if start == 0xFFFF: continue
            if start & 0x8000: raise SystemExit(f'segment {i} page {pg}: multi-start chains are 32-bit only')
            fo = segs[i][1] + pg * page_size + start
            while True:
                v = struct.unpack_from('<Q', b, fo)[0]
                if fmt == 1:
                    nxt = (v >> 51) & 0x7FF
                    if not (v >> 63) and not ((v >> 62) & 1):
                        tgt = (v & ((1 << 43) - 1)) + base
                        assert tgt < (1 << 43), f'slid target {tgt:#x} does not fit 43 bits'
                        v = (v & ~((1 << 43) - 1)) | tgt; nslid += 1
                else:
                    nxt = (v >> 51) & 0xFFF
                    if not (v >> 63):
                        tgt = (v & ((1 << 36) - 1)) + base
                        assert tgt < (1 << 36), f'slid target {tgt:#x} does not fit 36 bits'
                        v = (v & ~((1 << 36) - 1)) | tgt; nslid += 1
                struct.pack_into('<Q', b, fo, v)
                if not nxt: break
                fo += nxt * stride
    return nslid

def rebase(src, dst, base):
    b = bytearray(open(src, 'rb').read())
    magic, cputype = struct.unpack_from('<II', b, 0)
    if magic != MH_MAGIC_64 or cputype != 0x0100000C: sys.exit(f'{src}: not a thin arm64 Mach-O (magic {magic:#x}, cpu {cputype:#x})')
    ncmds = struct.unpack_from('<I', b, 16)[0]; o = 32; nseg = nsect = nsym = 0; segs, rinfo, chained = [], None, None
    for _ in range(ncmds):
        cmd, sz = struct.unpack_from('<II', b, o)
        if cmd in (LC_DYLD_INFO, LC_DYLD_INFO_ONLY): rinfo = struct.unpack_from('<II', b, o + 8)
        if cmd == LC_DYLD_CHAINED_FIXUPS: chained = struct.unpack_from('<I', b, o + 8)[0]
        if cmd == LC_SEGMENT_64:
            segs.append((b[o + 8:o + 24].split(b'\0')[0].decode(), struct.unpack_from('<Q', b, o + 40)[0]))
            vm = struct.unpack_from('<Q', b, o + 24)[0]
            name = b[o + 8:o + 24].split(b'\0')[0].decode()
            if name != '__PAGEZERO': struct.pack_into('<Q', b, o + 24, vm + base); nseg += 1
            ns = struct.unpack_from('<I', b, o + 64)[0]
            for k in range(ns):
                so = o + 72 + k * 80
                struct.pack_into('<Q', b, so + 32, struct.unpack_from('<Q', b, so + 32)[0] + base); nsect += 1
        elif cmd == LC_SYMTAB:
            symoff, nsyms = struct.unpack_from('<II', b, o + 8)
            for k in range(nsyms):
                no = symoff + k * 16; ntype = b[no + 4]
                if (ntype & 0x0E) == 0x0E:
                    struct.pack_into('<Q', b, no + 8, struct.unpack_from('<Q', b, no + 8)[0] + base); nsym += 1
        o += sz
    nreb = 0
    if rinfo and rinfo[1]:
        for fo in classic_rebase_slots(b, segs, *rinfo):
            struct.pack_into('<Q', b, fo, struct.unpack_from('<Q', b, fo)[0] + base); nreb += 1
    if chained is not None: nreb += chained_absolute_rebases(b, segs, chained, base)
    open(dst + '.tmp', 'wb').write(b); os.replace(dst + '.tmp', dst)
    print(f'{os.path.basename(src)} -> {dst} @ {base:#x}: {nseg} segments, {nsect} sections, {nsym} symbols moved'
          + (f', {nreb} absolute rebase pointers slid' if nreb else ''))
if __name__ == '__main__':
    rebase(sys.argv[1], sys.argv[2], int(sys.argv[3], 0))
