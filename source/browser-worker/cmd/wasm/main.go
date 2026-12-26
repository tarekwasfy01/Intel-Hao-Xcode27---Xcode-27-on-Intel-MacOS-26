//go:build js && wasm

package main

import (
	"intelhao/browserworker/leaf"
	"syscall/js"
)

func main() {
	fn := js.FuncOf(func(_ js.Value, args []js.Value) any {
		if len(args) != 1 {
			return js.Null()
		}
		b := make([]byte, args[0].Get("byteLength").Int())
		if len(b) != leaf.Size {
			return js.Null()
		}
		js.CopyBytesToGo(b, args[0])
		out, ok := leaf.Execute(b)
		if !ok {
			return js.Null()
		}
		a := js.Global().Get("Uint8Array").New(len(out))
		js.CopyBytesToJS(a, out)
		return a
	})
	js.Global().Set("haoLeaf", fn)
	select {}
}
