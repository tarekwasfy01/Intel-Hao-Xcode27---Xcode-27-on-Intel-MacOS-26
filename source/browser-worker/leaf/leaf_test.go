package leaf

import (
	"encoding/binary"
	"testing"
)

func TestAddSub(t *testing.T) {
	for _, tc := range []struct {
		i       uint32
		a, r, f uint64
	}{
		{0x91000400, 41, 42, Base},
		{0x31000400, 0xffffffff, 0, Base | ZF},
		{0x71000400, 0, 0xffffffff, Base | SF | CF},
		{0xf1000400, 1, 0, Base | ZF},
	} {
		b := make([]byte, Size)
		binary.LittleEndian.PutUint32(b, tc.i)
		binary.LittleEndian.PutUint64(b[4:], 0x2000)
		binary.LittleEndian.PutUint64(b[12:], Base)
		binary.LittleEndian.PutUint64(b[20:], tc.a)
		out, ok := Execute(b)
		if !ok {
			t.Fatal("rejected")
		}
		if r := binary.LittleEndian.Uint64(out[20:]); r != tc.r {
			t.Fatalf("%x result %x want %x", tc.i, r, tc.r)
		}
		if f := binary.LittleEndian.Uint64(out[12:]); f != tc.f {
			t.Fatalf("%x flags %x want %x", tc.i, f, tc.f)
		}
	}
}
