package recordjson

import (
	"encoding/json"

	"github.com/bluesky-social/indigo/atproto/atdata"
	"github.com/bluesky-social/indigo/atproto/syntax"
	"github.com/ipfs/go-cid"
	"github.com/multiformats/go-multihash"
)

// RecordCID uses the protocol's DAG-CBOR representation, including typed blob
// and CID links, rather than hashing JSON bytes.
func RecordCID(raw json.RawMessage) (syntax.CID, error) {
	value, err := Parse(raw)
	if err != nil {
		return "", err
	}
	encoded, err := atdata.MarshalCBOR(value)
	if err != nil {
		return "", err
	}
	valueCID, err := (cid.Prefix{Version: 1, Codec: cid.DagCBOR, MhType: multihash.SHA2_256, MhLength: 32}).Sum(encoded)
	return syntax.CID(valueCID.String()), err
}
