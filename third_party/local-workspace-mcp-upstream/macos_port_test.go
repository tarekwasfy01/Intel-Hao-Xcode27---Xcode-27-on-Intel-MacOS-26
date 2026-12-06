//go:build darwin

package main

import (
	"bytes"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"testing"
)

func TestDarwinReadOnlyMCPBoundary(t *testing.T) {
	for _, address := range []string{"127.0.0.1:8765", "[::1]:8765", "localhost:8765"} {
		if !isLoopbackAddress(address) {
			t.Errorf("expected loopback address to be accepted: %s", address)
		}
	}
	for _, address := range []string{"0.0.0.0:8765", "192.0.2.10:8765", ":8765", "bad"} {
		if isLoopbackAddress(address) {
			t.Errorf("expected non-loopback address to be rejected: %s", address)
		}
	}

	cfg := DefaultConfig()
	cfg.Roots = []RootConfig{{Name: "work", Path: t.TempDir(), Mode: "readwrite"}}
	if err := cfg.Prepare(); err != nil {
		t.Fatal(err)
	}
	s := NewServer(cfg)
	call := func(id int, method string, params any) RPCResponse {
		t.Helper()
		body, err := json.Marshal(map[string]any{"jsonrpc": "2.0", "id": id, "method": method, "params": params})
		if err != nil {
			t.Fatal(err)
		}
		req := httptest.NewRequest(http.MethodPost, "/mcp", bytes.NewReader(body))
		req.Header.Set("Content-Type", "application/json")
		rr := httptest.NewRecorder()
		s.HandleMCP(rr, req)
		var response RPCResponse
		if err := json.Unmarshal(rr.Body.Bytes(), &response); err != nil {
			t.Fatalf("invalid MCP response: %v: %s", err, rr.Body.String())
		}
		return response
	}
	listed := call(1, "tools/list", map[string]any{})
	if listed.Error != nil {
		t.Fatal(listed.Error)
	}
	tools := listed.Result.(map[string]any)["tools"].([]any)
	if len(tools) != 7 {
		t.Fatalf("expected 5 read-only filesystem tools and two installer UI requests, got %d", len(tools))
	}
	foundTunnelSetup := false
	foundInstallerAction := false
	for _, item := range tools {
		tool, ok := item.(map[string]any)
		if ok {
			switch tool["name"] {
			case "request_openai_tunnel_setup":
				foundTunnelSetup = true
			case "request_installer_action":
				foundInstallerAction = true
			}
		}
	}
	if !foundTunnelSetup {
		t.Fatal("expected the safe installer tunnel-setup UI request tool")
	}
	if !foundInstallerAction {
		t.Fatal("expected the confirmation-gated installer action request tool")
	}
	for _, name := range []string{"write_file", "delete_path", "run_command", "build_project", "agent_job_create"} {
		response := call(2, "tools/call", map[string]any{"name": name, "arguments": map[string]any{"root": "work"}})
		if response.Error == nil || response.Error.Code != -32601 {
			t.Errorf("expected %s to be rejected by the Darwin tool allowlist: %#v", name, response)
		}
	}
}
