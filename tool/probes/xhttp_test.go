package xhttp

import (
	"errors"
	"io"
	"os"
	"strings"
	"testing"
	"time"
)

func TestAuditProbeDeadlineReset(t *testing.T) {
	upR, upW := io.Pipe()
	defer upR.Close()
	downR, downW := io.Pipe()
	defer downW.Close()
	conn := &Conn{writer: upW, reader: downR, onClose: func() {}}
	defer conn.Close()
	_ = conn.SetReadDeadline(time.Now().Add(10 * time.Millisecond))
	result := make(chan error, 1)
	go func() { _, err := conn.Read(make([]byte, 1)); result <- err }()
	select {
	case err := <-result:
		if !errors.Is(err, os.ErrDeadlineExceeded) {
			t.Fatalf("timeout: %v", err)
		}
	case <-time.After(150 * time.Millisecond):
		_ = downR.Close()
		t.Fatal("read deadline did not interrupt operation")
	}
	_ = conn.SetReadDeadline(time.Time{})
	go func() { _, err := downW.Write([]byte("x")); result <- err }()
	b := make([]byte, 1)
	_, err := conn.Read(b)
	if err != nil {
		t.Fatalf("reset did not restore read: %v", err)
	}
	if string(b) != "x" {
		t.Fatal("data lost after reset")
	}
	<-result
}

func TestAuditProbeSessionAlphabet(t *testing.T) {
	_, err := (&Config{SessionTable: strings.Repeat("a", 32), SessionLength: "16"}).GetGenerateSessionID()
	if err == nil {
		t.Fatal("duplicate alphabet accepted")
	}
}
