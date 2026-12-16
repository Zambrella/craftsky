package tap

import (
	"bytes"
	"context"
	"errors"
	"fmt"
	"net/http"
	"slices"
	"strconv"
	"time"

	"github.com/coder/websocket"
	"github.com/ipld/go-ipld-prime/codec/dagcbor"
	"github.com/ipld/go-ipld-prime/node/basicnode"
)

// The relay owns the sequence space. Keep this aligned with Tap's TAP_RELAY_URL.
const productionRelayURL = "wss://europe.firehose.network/xrpc/com.atproto.sync.subscribeRepos"

const relayWindow = 5

// relayMedianTime tolerates up to two old timestamps among consecutive events.
// All five frames must validate, including the event at Tap's exact cursor.
// Never forward credentials, follow redirects, or feed replay data to ingestion.
func relayMedianTime(ctx context.Context, endpoint string, cursor int64, sampledAt time.Time) (time.Time, error) {
	if cursor < relayWindow {
		return time.Time{}, errors.New("insufficient relay history")
	}
	ctx, cancel := context.WithTimeout(ctx, 5*time.Second)
	defer cancel()
	opts := &websocket.DialOptions{HTTPClient: &http.Client{
		CheckRedirect: func(*http.Request, []*http.Request) error { return http.ErrUseLastResponse },
	}}
	// Europe starts strictly after the requested cursor. Ask for the
	// sequence immediately before the window.
	conn, _, err := websocket.Dial(ctx, endpoint+"?cursor="+strconv.FormatInt(cursor-relayWindow, 10), opts)
	if err != nil {
		return time.Time{}, err
	}
	defer conn.CloseNow()
	conn.SetReadLimit(2 << 20)
	var stamps [relayWindow]time.Time
	for i := range stamps {
		kind, frame, err := conn.Read(ctx)
		if err != nil {
			return time.Time{}, err
		}
		if kind != websocket.MessageBinary {
			return time.Time{}, errors.New("expected a binary relay event")
		}
		stamp, err := decodeRelayTime(frame, cursor-relayWindow+1+int64(i))
		if err != nil {
			return time.Time{}, err
		}
		if stamp.After(sampledAt.Add(5 * time.Second)) {
			return time.Time{}, errors.New("relay timestamp too far in future")
		}
		stamps[i] = stamp
	}
	slices.SortFunc(stamps[:], time.Time.Compare)
	return stamps[relayWindow/2], nil
}

// An XRPC stream frame consists of two consecutive DAG-CBOR objects. Reject
// control frames and cursor jumps (e.g. outside the replay window) rather
// than mistaking an unrelated event for proof that Tap is up to date.
func decodeRelayTime(frame []byte, cursor int64) (time.Time, error) {
	reader := bytes.NewReader(frame)
	header := basicnode.Prototype.Map.NewBuilder()
	headerOpts := dagcbor.DecodeOptions{DontParseBeyondEnd: true, AllocationBudget: 1024, MaxDepth: 2}
	if err := headerOpts.Decode(header, reader); err != nil {
		return time.Time{}, fmt.Errorf("relay header: %w", err)
	}
	h := header.Build()
	op, err := h.LookupByString("op")
	if err != nil {
		return time.Time{}, err
	}
	if code, err := op.AsInt(); err != nil || code != 1 {
		return time.Time{}, errors.New("expected relay message")
	}
	typ, err := h.LookupByString("t")
	if err != nil {
		return time.Time{}, err
	}
	switch name, _ := typ.AsString(); name {
	case "#commit", "#sync", "#identity", "#account":
	default:
		return time.Time{}, errors.New("expected sequenced relay event")
	}

	body := basicnode.Prototype.Map.NewBuilder()
	bodyOpts := dagcbor.DecodeOptions{AllowLinks: true, AllocationBudget: 3 << 20, MaxDepth: 16}
	if err := bodyOpts.Decode(body, reader); err != nil {
		return time.Time{}, fmt.Errorf("relay body: %w", err)
	}
	event := body.Build()
	seq, err := event.LookupByString("seq")
	if err != nil {
		return time.Time{}, err
	}
	if value, err := seq.AsInt(); err != nil || value != cursor {
		return time.Time{}, errors.New("relay cursor mismatch")
	}
	stamp, err := event.LookupByString("time")
	if err != nil {
		return time.Time{}, err
	}
	raw, err := stamp.AsString()
	if err != nil {
		return time.Time{}, err
	}
	return time.Parse(time.RFC3339Nano, raw)
}
