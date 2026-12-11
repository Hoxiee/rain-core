// Package xhttp_test benchmarks the public packet-up client, so the same file
// compiles against stock mihomo and every fork. The harness copies it into a
// checkout's transport/xhttp directory and runs it with `go test -bench`.
package xhttp_test

import (
	"bytes"
	"context"
	"io"
	"net"
	"sync/atomic"
	"testing"
	"time"

	"github.com/metacubex/http"
	"github.com/metacubex/http/httptrace"
	"github.com/metacubex/mihomo/transport/xhttp"
)

type benchTransport struct {
	cfg   *xhttp.Config
	delay time.Duration
	open  atomic.Int32
	max   atomic.Int32
}

func (t *benchTransport) RoundTrip(req *http.Request) (*http.Response, error) {
	_, seq := t.cfg.ExtractMetaFromRequest(req, t.cfg.NormalizedPath())
	if seq == "" { // the download request
		if trace := httptrace.ContextClientTrace(req.Context()); trace != nil && trace.GotConn != nil {
			trace.GotConn(httptrace.GotConnInfo{Conn: benchConn{}})
		}
		return &http.Response{
			StatusCode: http.StatusOK,
			Status:     "200 OK",
			Body:       io.NopCloser(bytes.NewReader(nil)),
			Header:     make(http.Header),
		}, nil
	}
	trace := httptrace.ContextClientTrace(req.Context())
	if trace != nil && trace.WroteHeaders != nil {
		trace.WroteHeaders()
	}
	if req.Body != nil {
		_, _ = io.Copy(io.Discard, req.Body)
		_ = req.Body.Close()
	}
	if trace != nil && trace.WroteRequest != nil {
		trace.WroteRequest(httptrace.WroteRequestInfo{})
	}
	open := t.open.Add(1)
	for m := t.max.Load(); open > m && !t.max.CompareAndSwap(m, open); m = t.max.Load() {
	}
	defer t.open.Add(-1)
	if t.delay > 0 {
		select {
		case <-time.After(t.delay):
		case <-req.Context().Done():
			return nil, req.Context().Err()
		}
	}
	return &http.Response{
		StatusCode: http.StatusOK,
		Status:     "200 OK",
		Body:       io.NopCloser(bytes.NewReader(nil)),
		Header:     make(http.Header),
	}, nil
}

// BenchmarkPacketUpPublic measures a real xhttp.Client and packet-up conn over
// a fake transport with a fixed response delay. It is the cross-core baseline:
// stock mihomo waits for every response; pipelined cores keep a window open.
func BenchmarkPacketUpPublic(b *testing.B) {
	data := make([]byte, 1<<20)
	for _, rtt := range []struct {
		name  string
		delay time.Duration
	}{
		{"rtt0", 0},
		{"rtt30ms", 30 * time.Millisecond},
		{"rtt150ms", 150 * time.Millisecond},
	} {
		for _, interval := range []struct {
			name string
			ms   string
		}{
			{"interval1ms", "1"},
			{"interval30ms", "30"},
		} {
			b.Run(rtt.name+"/"+interval.name, func(b *testing.B) {
				cfg := &xhttp.Config{
					Host:                 "bench.example",
					Path:                 "/xhttp",
					Mode:                 "packet-up",
					ScMaxEachPostBytes:   "65536",
					ScMinPostsIntervalMs: interval.ms,
				}
				makeTransport := func() http.RoundTripper {
					return &benchTransport{cfg: cfg, delay: rtt.delay}
				}
				client, err := xhttp.NewClient(cfg, makeTransport, makeTransport, false)
				if err != nil {
					b.Fatal(err)
				}
				defer client.Close()
				conn, err := client.DialPacketUp(context.Background())
				if err != nil {
					b.Fatal(err)
				}
				b.SetBytes(int64(len(data)))
				b.ReportAllocs()
				b.ResetTimer()
				for i := 0; i < b.N; i++ {
					if err := writePieces(conn, data, 16<<10); err != nil {
						b.Fatal(err)
					}
				}
				if err := conn.Close(); err != nil {
					b.Fatal(err)
				}
				b.StopTimer()
			})
		}
	}
}

func writePieces(w io.Writer, data []byte, piece int) error {
	for len(data) > 0 {
		n := piece
		if n > len(data) {
			n = len(data)
		}
		if _, err := w.Write(data[:n]); err != nil {
			return err
		}
		data = data[n:]
	}
	return nil
}

type benchAddr string

func (a benchAddr) Network() string { return "tcp" }
func (a benchAddr) String() string  { return string(a) }

type benchConn struct{}

func (benchConn) Read([]byte) (int, error)         { return 0, io.EOF }
func (benchConn) Write(b []byte) (int, error)      { return len(b), nil }
func (benchConn) Close() error                     { return nil }
func (benchConn) LocalAddr() net.Addr              { return benchAddr("local") }
func (benchConn) RemoteAddr() net.Addr             { return benchAddr("remote") }
func (benchConn) SetDeadline(time.Time) error      { return nil }
func (benchConn) SetReadDeadline(time.Time) error  { return nil }
func (benchConn) SetWriteDeadline(time.Time) error { return nil }
