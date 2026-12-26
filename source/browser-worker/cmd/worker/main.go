package main

import (
	"crypto/ecdsa"
	"crypto/elliptic"
	"crypto/rand"
	"crypto/subtle"
	"crypto/tls"
	"crypto/x509"
	"encoding/base64"
	"encoding/hex"
	"encoding/json"
	"flag"
	"fmt"
	"io"
	"log"
	"math/big"
	"net"
	"net/http"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"sync"
	"time"

	"intelhao/browserworker/leaf"
)

type job struct {
	id     string
	input  []byte
	result chan []byte
}
type broker struct {
	sync.Mutex
	pending map[string]*job
	queue   chan *job
}

func random() string {
	b := make([]byte, 24)
	if _, err := rand.Read(b); err != nil {
		panic(err)
	}
	return hex.EncodeToString(b)
}
func (b *broker) submit(data []byte) []byte {
	j := &job{random(), data, make(chan []byte, 1)}
	b.Lock()
	b.pending[j.id] = j
	b.Unlock()
	defer func() { b.Lock(); delete(b.pending, j.id); b.Unlock() }()
	select {
	case b.queue <- j:
	default:
		return nil
	}
	select {
	case out := <-j.result:
		return out
	case <-time.After(40 * time.Millisecond):
		return nil
	}
}
func cert(ips []net.IP) tls.Certificate {
	key, err := ecdsa.GenerateKey(elliptic.P256(), rand.Reader)
	if err != nil {
		log.Fatal(err)
	}
	serial, err := rand.Int(rand.Reader, new(big.Int).Lsh(big.NewInt(1), 128))
	if err != nil {
		log.Fatal(err)
	}
	now := time.Now()
	template := x509.Certificate{SerialNumber: serial, NotBefore: now.Add(-time.Hour), NotAfter: now.Add(24 * time.Hour), IPAddresses: ips, DNSNames: []string{"localhost"}, KeyUsage: x509.KeyUsageDigitalSignature, ExtKeyUsage: []x509.ExtKeyUsage{x509.ExtKeyUsageServerAuth}}
	der, err := x509.CreateCertificate(rand.Reader, &template, &template, &key.PublicKey, key)
	if err != nil {
		log.Fatal(err)
	}
	return tls.Certificate{Certificate: [][]byte{der}, PrivateKey: key}
}
func main() {
	home, _ := os.UserHomeDir()
	dir := flag.String("state", filepath.Join(home, "Library/Application Support/Intel-Hao-Xcode27/browser-worker"), "private state directory")
	listen := flag.String("listen", "0.0.0.0:18765", "HTTPS listen address; LAN access requires pairing token")
	web := flag.String("web", "", "directory containing browser assets")
	open := flag.Bool("open", false, "open pairing page on this Mac")
	flag.Parse()
	if *web == "" {
		exe, _ := os.Executable()
		*web = filepath.Join(filepath.Dir(exe), "worker-web")
	}
	if err := os.MkdirAll(*dir, 0700); err != nil {
		log.Fatal(err)
	}
	info, err := os.Lstat(*dir)
	if err != nil || !info.IsDir() || info.Mode().Perm()&0077 != 0 {
		log.Fatal("state directory must be private (0700)")
	}
	socket := filepath.Join(*dir, "worker.sock")
	// Never unlink an active listener.
	if conn, e := net.DialTimeout("unix", socket, 100*time.Millisecond); e == nil {
		conn.Close()
		log.Fatal("worker already running")
	}
	if err := os.Remove(socket); err != nil && !os.IsNotExist(err) {
		log.Fatal(err)
	}
	local, err := net.Listen("unix", socket)
	if err != nil {
		log.Fatal(err)
	}
	defer os.Remove(socket)
	if err = os.Chmod(socket, 0600); err != nil {
		log.Fatal(err)
	}
	b := &broker{pending: make(map[string]*job), queue: make(chan *job, 64)}
	// Bound concurrent local requests and keep the translator's deadline short.
	slots := make(chan struct{}, 64)
	go func() {
		for {
			c, e := local.Accept()
			if e != nil {
				return
			}
			select {
			case slots <- struct{}{}:
				go func() {
					defer func() { <-slots; c.Close() }()
					c.SetDeadline(time.Now().Add(60 * time.Millisecond))
					in := make([]byte, leaf.Size)
					if _, e := io.ReadFull(c, in); e != nil {
						return
					}
					out := b.submit(in)
					if len(out) == leaf.Size {
						c.Write(out)
					}
				}()
			default:
				c.Close()
			}
		}
	}()
	token := random()
	ips := []net.IP{net.ParseIP("127.0.0.1")}
	var addresses []string
	interfaces, _ := net.InterfaceAddrs()
	_, port, err := net.SplitHostPort(*listen)
	if err != nil {
		log.Fatal(err)
	}
	for _, a := range interfaces {
		n, ok := a.(*net.IPNet)
		if !ok || n.IP.IsLoopback() || n.IP.To4() == nil || !n.IP.IsPrivate() {
			continue
		}
		ips = append(ips, n.IP)
		addresses = append(addresses, "https://"+net.JoinHostPort(n.IP.String(), port)+"/#"+token)
	}
	localURL := "https://" + net.JoinHostPort("127.0.0.1", port) + "/#" + token
	mux := http.NewServeMux()
	authorized := func(r *http.Request) bool {
		return subtle.ConstantTimeCompare([]byte(r.Header.Get("Authorization")), []byte("Bearer "+token)) == 1
	}
	mux.HandleFunc("/v1/info", func(w http.ResponseWriter, r *http.Request) {
		if !authorized(r) {
			http.Error(w, "unauthorized", 401)
			return
		}
		json.NewEncoder(w).Encode(addresses)
	})
	mux.HandleFunc("/v1/job", func(w http.ResponseWriter, r *http.Request) {
		if r.Method != "GET" || !authorized(r) {
			http.Error(w, "unauthorized", 401)
			return
		}
		timer := time.NewTimer(10 * time.Second)
		defer timer.Stop()
		for {
			select {
			case j := <-b.queue:
				b.Lock()
				_, live := b.pending[j.id]
				b.Unlock()
				if !live {
					continue
				}
				json.NewEncoder(w).Encode(struct {
					ID   string `json:"id"`
					Data string `json:"data"`
				}{j.id, base64.StdEncoding.EncodeToString(j.input)})
				return
			case <-timer.C:
				w.WriteHeader(204)
				return
			case <-r.Context().Done():
				return
			}
		}
	})
	mux.HandleFunc("/v1/result", func(w http.ResponseWriter, r *http.Request) {
		if r.Method != "POST" || !authorized(r) {
			http.Error(w, "unauthorized", 401)
			return
		}
		var v struct {
			ID   string `json:"id"`
			Data string `json:"data"`
		}
		if json.NewDecoder(http.MaxBytesReader(w, r.Body, 2048)).Decode(&v) != nil {
			http.Error(w, "bad request", 400)
			return
		}
		data, e := base64.StdEncoding.DecodeString(v.Data)
		if e != nil || len(data) != leaf.Size {
			http.Error(w, "bad data", 400)
			return
		}
		b.Lock()
		j := b.pending[v.ID]
		b.Unlock()
		if j == nil {
			http.Error(w, "expired", 410)
			return
		}
		select {
		case j.result <- data:
		default:
		}
		w.WriteHeader(204)
	})
	mux.Handle("/", http.FileServer(http.Dir(*web)))
	server := &http.Server{Handler: http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("Cache-Control", "no-store")
		w.Header().Set("X-Content-Type-Options", "nosniff")
		mux.ServeHTTP(w, r)
	}), ReadHeaderTimeout: 5 * time.Second, IdleTimeout: 30 * time.Second, TLSConfig: &tls.Config{MinVersion: tls.VersionTLS12, Certificates: []tls.Certificate{cert(ips)}}}
	listener, err := net.Listen("tcp", *listen)
	if err != nil {
		log.Fatal(err)
	}
	fmt.Println("Local pairing page:", localURL)
	if !strings.HasPrefix(*listen, "127.0.0.1:") {
		for _, a := range addresses {
			fmt.Println("Phone pairing URL:", a)
		}
	}
	if *open {
		_ = exec.Command("/usr/bin/open", localURL).Start()
	}

	log.Fatal(server.ServeTLS(listener, "", ""))
}
