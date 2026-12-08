package custom

import (
	"net"
	"testing"
	"time"
)

func TestAuditProbeReadBeforeWriteClose(t *testing.T) {
	raw, peer := net.Pipe()
	defer peer.Close()
	conn, err := NewConnClientTCP(&TCPConfig{}, raw)
	if err != nil {
		t.Fatal(err)
	}
	result := make(chan error, 1)
	go func() { _, err := conn.Read(make([]byte, 1)); result <- err }()
	_ = conn.Close()
	select {
	case err := <-result:
		if err == nil {
			t.Fatal("closed read succeeded")
		}
	case <-time.After(150 * time.Millisecond):
		t.Fatal("read remains blocked after close")
	}
}

func TestAuditProbeUDPBufferBound(t *testing.T) {
	raw, err := net.ListenPacket("udp", "127.0.0.1:0")
	if err != nil {
		t.Fatal(err)
	}
	defer raw.Close()
	sender, err := net.ListenPacket("udp", "127.0.0.1:0")
	if err != nil {
		t.Fatal(err)
	}
	defer sender.Close()
	conn, err := NewConnServerUDP(&UDPConfig{}, raw)
	if err != nil {
		t.Fatal(err)
	}
	_ = conn.SetReadDeadline(time.Now().Add(time.Second))
	_, err = sender.WriteTo(make([]byte, 128), raw.LocalAddr())
	if err != nil {
		t.Fatal(err)
	}
	b := make([]byte, 8)
	n, _, err := conn.ReadFrom(b)
	if err != nil {
		t.Fatal(err)
	}
	if n > len(b) {
		t.Fatalf("ReadFrom returned %d for %d-byte buffer", n, len(b))
	}
}
