//go:build linux && cgo

// Exercise the library through wireguard-go and a synthetic in-process network.
// This test never creates a system interface, talks to an iPhone or changes a
// location. The synthetic keys are never written to disk.
package main

/*
#cgo LDFLAGS: -L${SRCDIR}/../../.build/phone-link-check/release -lelsepin_route_index -ldl -lpthread -lm
#include <stdint.h>
extern int32_t ep_phone_link_start(const uint8_t *, const uint8_t *);
extern uint64_t ep_phone_link_begin(void);
extern void ep_phone_link_end(uint64_t owner);
extern void ep_phone_link_stop(void);
*/
import "C"
import (
	"bytes"
	"context"
	"crypto/ecdh"
	"crypto/rand"
	"encoding/base64"
	"fmt"
	"golang.zx2c4.com/wireguard/conn"
	"golang.zx2c4.com/wireguard/device"
	"golang.zx2c4.com/wireguard/tun/netstack"
	"io"
	"net"
	"net/netip"
	"os/exec"
	"strings"
	"time"
)

func check(err error) {
	if err != nil {
		panic(err)
	}
}

// Enforce the complete profile contract before using those same keys,
// endpoints, MTU and addresses with the independent WireGuard implementation.
func checkProfile(client, server []byte) {
	clientKey := base64.StdEncoding.EncodeToString(client)
	peerKey := base64.StdEncoding.EncodeToString(server)
	cmd := exec.Command("../../.build/phone-link-check/check-profile")
	cmd.Stdin = strings.NewReader(clientKey + "\n" + peerKey + "\n")
	raw, err := cmd.Output()
	check(err)
	expected := fmt.Sprintf(`[Interface]
PrivateKey = %s
Address = 10.77.42.2/32
MTU = 1280

[Peer]
PublicKey = %s
AllowedIPs = 10.77.42.1/32
Endpoint = 127.0.0.1:52183`, clientKey, peerKey)
	if strings.TrimSpace(string(raw)) != expected {
		panic("Unexpected Swift WireGuard profile, contents withheld")
	}
}

func main() {
	for i := 0; i < 4; i++ {
		checkPeer()
	}
}

func start(server, client *ecdh.PrivateKey) {
	sec := server.Bytes()
	pub := client.PublicKey().Bytes()
	if C.ep_phone_link_start((*C.uint8_t)(&sec[0]), (*C.uint8_t)(&pub[0])) != 1 {
		panic("peer start")
	}
}

func checkPeer() {
	server, err := ecdh.X25519().GenerateKey(rand.Reader)
	check(err)
	client, err := ecdh.X25519().GenerateKey(rand.Reader)
	check(err)
	start(server, client)
	defer C.ep_phone_link_stop()
	ip := netip.MustParseAddr("10.77.42.2")
	tun, vnet, err := netstack.CreateNetTUN([]netip.Addr{ip}, nil, 1280)
	check(err)
	peer := device.NewDevice(tun, conn.NewDefaultBind(), device.NewLogger(device.LogLevelSilent, ""))
	defer peer.Close()
	configure := func(server *ecdh.PrivateKey) {
		checkProfile(client.Bytes(), server.PublicKey().Bytes())
		if peer.IpcSet(fmt.Sprintf("private_key=%x\nreplace_peers=true\npublic_key=%x\nallowed_ip=10.77.42.1/32\nendpoint=127.0.0.1:52183\n", client.Bytes(), server.PublicKey().Bytes())) != nil {
			panic("could not configure synthetic client, contents withheld")
		}
	}
	configure(server)
	check(peer.Up())
	local, err := vnet.ListenTCPAddrPort(netip.MustParseAddrPort("10.77.42.2:49152"))
	check(err)
	defer local.Close()
	dataService, err := vnet.ListenTCPAddrPort(netip.MustParseAddrPort("10.77.42.2:60741"))
	check(err)
	defer dataService.Close()
	// Echo random payloads on both simulated service connections.
	for _, listener := range []net.Listener{local, dataService} {
		go func(l net.Listener) {
			for {
				c, e := l.Accept()
				if e != nil {
					return
				}
				go func() { defer c.Close(); io.Copy(c, c) }()
			}
		}(listener)
	}
	dst := netip.MustParseAddrPort("10.77.42.1:49152")
	// Match LocationEngine: open and close the probe before reserving the two service connections.
	probe := func() {
		ctx, cancel := context.WithTimeout(context.Background(), 2750*time.Millisecond)
		defer cancel()
		link, err := vnet.DialContextTCPAddrPort(ctx, dst)
		check(err)
		check(link.Close())
	}
	for i := 0; i < 12; i++ {
		switch i {
		case 3:
			// Simulate an outer socket change while preserving session keys.
			check(peer.IpcSet("listen_port=0\n"))
		case 6:
			// Elsepin exited but the VPN extension kept the old session.
			C.ep_phone_link_stop()
			start(server, client)
		case 9:
			// The user restarted the VPN without restarting Elsepin.
			check(peer.Down())
			check(peer.Up())
		}
		probe()
		owner := C.ep_phone_link_begin()
		if owner == 0 {
			panic("paired channel occupied")
		}
		// Match the WireGuard grace period in DeveloperTunnelProbe.
		ctx, cancel := context.WithTimeout(context.Background(), 2750*time.Millisecond)
		link, err := vnet.DialContextTCPAddrPort(ctx, dst)
		cancel()
		if err != nil {
			panic(fmt.Sprintf("synthetic connection %d failed: %v", i+1, err))
		}
		check(link.SetDeadline(time.Now().Add(4 * time.Second)))
		send := make([]byte, 32768)
		_, err = rand.Read(send)
		check(err)
		_, err = link.Write(send)
		check(err)
		recv := make([]byte, len(send))
		_, err = io.ReadFull(link, recv)
		check(err)
		if !bytes.Equal(send, recv) {
			panic("echo changed")
		}
		ctx2, cancel2 := context.WithTimeout(context.Background(), 2750*time.Millisecond)
		second, err := vnet.DialContextTCPAddrPort(ctx2, netip.MustParseAddrPort("10.77.42.1:60741"))
		cancel2()
		check(err)
		check(second.SetDeadline(time.Now().Add(4 * time.Second)))
		_, err = second.Write(send)
		check(err)
		_, err = io.ReadFull(second, recv)
		check(err)
		if !bytes.Equal(send, recv) {
			panic("second stream changed")
		}
		second.Close()
		link.Close()
		C.ep_phone_link_end(owner)
	}
	// Changing only the server key must retire the old session immediately.
	replacement, err := ecdh.X25519().GenerateKey(rand.Reader)
	check(err)
	start(replacement, client)
	ctx, cancel := context.WithTimeout(context.Background(), 2750*time.Millisecond)
	defer cancel()
	conn, err := vnet.DialContextTCPAddrPort(ctx, dst)
	if err == nil {
		conn.Close()
		panic("old profile still connected after server key change")
	}
	if ctx.Err() != context.DeadlineExceeded {
		panic("unexpected failure testing revoked profile")
	}
	// The interface still has the same IP. Reimport the profile for this
	// synthetic installation, then require an actual bidirectional response.
	check(peer.Down())
	configure(replacement)
	check(peer.Up())
	probe()
	ctx3, cancel3 := context.WithTimeout(context.Background(), 2750*time.Millisecond)
	defer cancel3()
	recovered, err := vnet.DialContextTCPAddrPort(ctx3, dst)
	check(err)
	defer recovered.Close()
	check(recovered.SetDeadline(time.Now().Add(4 * time.Second)))
	payload := []byte("current profile")
	_, err = recovered.Write(payload)
	check(err)
	answer := make([]byte, len(payload))
	_, err = io.ReadFull(recovered, answer)
	check(err)
	if !bytes.Equal(payload, answer) {
		panic("recovery echo changed")
	}
	fmt.Println("verified 12 preflights + two-stage exchanges, UDP rebind, helper and client restarts, stale profile timeout and fresh profile recovery")
}
