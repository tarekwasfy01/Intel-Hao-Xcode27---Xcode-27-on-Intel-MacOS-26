// Package leaf implements bounded register-only A64 operations.
// Wire format is little endian instruction (4), PC (8), flags (8), X0..SP (256).
package leaf

import (
	"encoding/binary"
	"math/bits"
)

const Size = 276
const (
	SF   uint64 = 1 << 15
	ZF   uint64 = 1 << 14
	CF   uint64 = 1 << 8
	OF   uint64 = 1
	Base uint64 = 0x200
)

func Execute(in []byte) ([]byte, bool) {
	if len(in) != Size {
		return nil, false
	}
	i := binary.LittleEndian.Uint32(in)
	pc := binary.LittleEndian.Uint64(in[4:])
	if pc&3 != 0 || pc > ^uint64(0)-4 {
		return nil, false
	}
	if i&0x1f800000 == 0x12800000 || i&0x1f000000 == 0x0a000000 ||
		i&0x1f200000 == 0x0b000000 {
		return register(in, i, pc)
	}
	if i&0x1f800000 != 0x11000000 {
		return nil, false
	}
	width := uint(64)
	if i>>31 == 0 {
		width = 32
	}
	sub := i&(1<<30) != 0
	set := i&(1<<29) != 0
	rn := (i >> 5) & 31
	rd := i & 31
	a := binary.LittleEndian.Uint64(in[20+rn*8:])
	b := uint64((i >> 10) & 4095)
	if i&(1<<22) != 0 {
		b <<= 12
	}
	mask := ^uint64(0)
	if width == 32 {
		mask = 0xffffffff
	}
	a &= mask
	var r, carry uint64
	if sub {
		r, carry = bits.Sub64(a, b, 0)
	} else {
		r, carry = bits.Add64(a, b, 0)
	}
	r &= mask
	if width == 32 {
		if sub {
			if a < b {
				carry = 1
			} else {
				carry = 0
			}
		} else {
			carry = (a + b) >> 32
		}
	}
	out := append([]byte(nil), in...)
	binary.LittleEndian.PutUint64(out[4:], pc+4)
	if rd != 31 || !set {
		binary.LittleEndian.PutUint64(out[20+rd*8:], r)
	}
	if set {
		sign := uint64(1) << (width - 1)
		overflow := ((^(a ^ b)) & (a ^ r) & sign) != 0
		if sub {
			overflow = ((a ^ b) & (a ^ r) & sign) != 0
		}
		f := Base
		if r&sign != 0 {
			f |= SF
		}
		if r == 0 {
			f |= ZF
		}
		// Hao stores x86 carry, the inverse of A64 C.
		if (!sub && carry == 0) || (sub && carry != 0) {
			f |= CF
		}
		if overflow {
			f |= OF
		}
		binary.LittleEndian.PutUint64(out[12:], f)
	}
	return out, true
}

// register handles move-wide, logical shifted register and add/sub shifted
// register. Register 31 is the zero register in these instruction classes.
func register(in []byte, i uint32, pc uint64) ([]byte, bool) {
	width := uint(64)
	if i>>31 == 0 {
		width = 32
	}
	mask := ^uint64(0)
	if width == 32 {
		mask = 0xffffffff
	}
	rd, rn := i&31, (i>>5)&31
	read := func(r uint32) uint64 {
		if r == 31 {
			return 0
		}
		return binary.LittleEndian.Uint64(in[20+r*8:]) & mask
	}
	out := append([]byte(nil), in...)
	binary.LittleEndian.PutUint64(out[4:], pc+4)
	var result uint64
	var flags uint64
	setFlags := false
	if i&0x1f800000 == 0x12800000 {
		hw, op := (i>>21)&3, (i>>29)&3
		if (width == 32 && hw >= 2) || op == 1 {
			return nil, false
		}
		shift := hw * 16
		imm := uint64((i>>5)&0xffff) << shift
		switch op {
		case 0:
			result = ^imm
		case 2:
			result = imm
		case 3:
			result = (read(rd) &^ (uint64(0xffff) << shift)) | imm
		}
	} else {
		rm, amount, kind := (i>>16)&31, (i>>10)&63, (i>>22)&3
		if uint(amount) >= width {
			return nil, false
		}
		a, b := read(rn), read(rm)
		switch kind {
		case 0:
			b = (b << amount) & mask
		case 1:
			b >>= amount
		case 2:
			if width == 32 {
				b = uint64(uint32(int32(b) >> amount))
			} else {
				b = uint64(int64(b) >> amount)
			}
		case 3:
			if i&0x1f000000 != 0x0a000000 {
				return nil, false
			}
			b = bits.RotateLeft64(b, -int(amount))
			if width == 32 {
				b = uint64(bits.RotateLeft32(uint32(read(rm)), -int(amount)))
			}
		}
		if i&0x1f000000 == 0x0a000000 {
			if i&(1<<21) != 0 {
				b = ^b
			}
			op := (i >> 29) & 3
			switch op {
			case 0, 3:
				result = a & b
			case 1:
				result = a | b
			case 2:
				result = a ^ b
			}
			if op == 3 {
				setFlags = true
				flags = Base | CF
				result &= mask
				if result == 0 {
					flags |= ZF
				}
				if result&(uint64(1)<<(width-1)) != 0 {
					flags |= SF
				}
			}
		} else {
			sub := i&(1<<30) != 0
			var carry uint64
			if sub {
				result, carry = bits.Sub64(a, b, 0)
			} else {
				result, carry = bits.Add64(a, b, 0)
			}
			result &= mask
			if width == 32 {
				if sub {
					if a < b {
						carry = 1
					} else {
						carry = 0
					}
				} else {
					carry = (a + b) >> 32
				}
			}
			if i&(1<<29) != 0 {
				setFlags = true
				sign := uint64(1) << (width - 1)
				overflow := ((^(a ^ b)) & (a ^ result) & sign) != 0
				if sub {
					overflow = ((a ^ b) & (a ^ result) & sign) != 0
				}
				flags = Base
				if result == 0 {
					flags |= ZF
				}
				if result&sign != 0 {
					flags |= SF
				}
				if (!sub && carry == 0) || (sub && carry != 0) {
					flags |= CF
				}
				if overflow {
					flags |= OF
				}
			}
		}
	}
	if rd != 31 {
		binary.LittleEndian.PutUint64(out[20+rd*8:], result&mask)
	}
	if setFlags {
		binary.LittleEndian.PutUint64(out[12:], flags)
	}
	return out, true
}
