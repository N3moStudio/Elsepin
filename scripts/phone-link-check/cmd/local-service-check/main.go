// Run the same Swift packet function as the test extension between the two
// ends of an in-memory TCP connection. No host interfaces or sockets are used.
package main

import (
	"bufio"
	"bytes"
	"context"
	"crypto/rand"
	"encoding/base64"
	"encoding/binary"
	"fmt"
	"io"
	"net/netip"
	"os"
	"os/exec"
	"time"

	"golang.zx2c4.com/wireguard/tun/netstack"
)

const (
	mtu       = 1280
	rounds    = 12
	payload   = 32 * 1024
	service   = 49152
	forbidden = 49153
)

func check(err error) {
	if err != nil {
		panic(err)
	}
}

// CloseWrite and the extra byte in the read limit require an orderly EOF on
// both ends. A reset, timeout, truncated reply or extra byte fails the run.
func exercise(vnet *netstack.Net, ip netip.Addr) {
	listener, err := vnet.ListenTCPAddrPort(netip.AddrPortFrom(ip, service))
	check(err)
	defer listener.Close()
	peer := netip.MustParseAddr("10.77.43.1")
	for i := 0; i < rounds; i++ {
		ctx, cancel := context.WithTimeout(context.Background(), 3*time.Second)
		client, err := vnet.DialContextTCPAddrPort(ctx, netip.AddrPortFrom(peer, service))
		cancel()
		check(err)
		server, err := listener.Accept()
		check(err)
		deadline := time.Now().Add(4 * time.Second)
		check(client.SetDeadline(deadline))
		check(server.SetDeadline(deadline))

		sent := make([]byte, payload)
		_, err = rand.Read(sent)
		check(err)
		_, err = client.Write(sent)
		check(err)
		check(client.CloseWrite())
		received, err := io.ReadAll(io.LimitReader(server, payload+1))
		check(err)
		if !bytes.Equal(sent, received) {
			panic("synthetic TCP request changed")
		}
		_, err = server.Write(received)
		check(err)
		check(server.Close())
		reply, err := io.ReadAll(io.LimitReader(client, payload+1))
		check(err)
		if !bytes.Equal(sent, reply) {
			panic("synthetic TCP reply changed")
		}
		check(client.Close())
	}

	// Generate a genuine SYN for a different service. A timeout is necessary
	// but insufficient: the main loop also requires an explicit Swift drop.
	ctx, cancel := context.WithTimeout(context.Background(), 500*time.Millisecond)
	defer cancel()
	_, err = vnet.DialContextTCPAddrPort(ctx, netip.AddrPortFrom(peer, forbidden))
	if err == nil || ctx.Err() != context.DeadlineExceeded {
		panic("out-of-scope connection was not silently dropped")
	}
}

func main() {
	if len(os.Args) != 2 {
		panic("provide the path to the compiled LocalServiceProbe")
	}
	timeout := time.AfterFunc(30*time.Second, func() { panic("local TCP check timed out") })
	defer timeout.Stop()
	probe := exec.Command(os.Args[1])
	probe.Stderr = os.Stderr
	input, err := probe.StdinPipe()
	check(err)
	output, err := probe.StdoutPipe()
	check(err)
	check(probe.Start())
	defer input.Close()
	reader := bufio.NewReader(output)

	ip := netip.MustParseAddr("10.77.43.2")
	device, vnet, err := netstack.CreateNetTUN([]netip.Addr{ip}, nil, mtu)
	check(err)
	defer device.Close()
	packets := make(chan []byte, 128)
	finished := make(chan struct{})
	go func() {
		exercise(vnet, ip)
		close(finished)
	}()
	// Keep reads separate from injection, which can trigger an immediate ACK.
	go func() {
		for {
			frame := make([]byte, mtu+1)
			sizes := []int{0}
			n, err := device.Read([][]byte{frame}, sizes, 0)
			if err == os.ErrClosed {
				return
			}
			check(err)
			if n != 1 || sizes[0] < 40 || sizes[0] > mtu {
				panic("invalid TCP packet from netstack")
			}
			select {
			case packets <- frame[:sizes[0]]:
			case <-finished:
				return
			}
		}
	}()

	rejected := false
	for {
		select {
		case packet := <-packets:
			_, err := fmt.Fprintln(input, base64.StdEncoding.EncodeToString(packet))
			check(err)
			line, err := reader.ReadSlice('\n')
			check(err)
			// A SYN-ACK to a client using port 49153 is still in scope.
			if binary.BigEndian.Uint16(packet[22:24]) == forbidden && packet[33]&0x12 == 0x02 {
				if string(line) != "DROP\n" {
					panic("Swift accepted a SYN for an unrelated service")
				}
				rejected = true
				continue
			}
			reply, err := base64.StdEncoding.DecodeString(string(line[:len(line)-1]))
			check(err)
			// Check all bytes, then deliver the actual Swift response.
			packet[15], packet[19] = packet[19], packet[15]
			if !bytes.Equal(reply, packet) {
				panic("Swift dropped or incorrectly rewrote an allowed packet")
			}
			_, err = device.Write([][]byte{reply}, 0)
			check(err)
		case <-finished:
			if !rejected {
				panic("missing Swift rejection of an out-of-scope SYN")
			}
			check(input.Close())
			check(probe.Wait())
			fmt.Printf("Swift local packets: %d TCP handshakes, 32 KiB round trips and orderly shutdowns, unrelated SYN rejected\n", rounds)
			return
		}
	}
}
