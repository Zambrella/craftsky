package collections

import (
	"errors"
	"strings"
	"unicode/utf8"

	"github.com/rivo/uniseg"
)

var (
	ErrName        = errors.New("invalid collection name")
	ErrDescription = errors.New("invalid collection description")
)

func ValidateText(name, description string) error {
	if len(name) > 500 || !utf8.ValidString(name) || strings.TrimSpace(name) == "" || uniseg.GraphemeClusterCount(name) > 50 {
		return ErrName
	}
	if len(description) > 5000 || !utf8.ValidString(description) || uniseg.GraphemeClusterCount(description) > 500 {
		return ErrDescription
	}
	return nil
}
