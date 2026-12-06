//go:build !darwin

package main

import "fmt"

func requestOpenAITunnelSetup() error {
	return fmt.Errorf("installer UI requests are available only in the macOS app")
}
