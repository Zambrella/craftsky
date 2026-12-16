package api

import (
	"slices"
	"strings"
	"unicode"
)

// searchWords tokenises unquoted input without expanding the submitted words.
func searchWords(query string, skipFiller bool) []string {
	// Keep decimal measurements intact so query and field lexemes agree (for
	// example 4.5mm). Other punctuation continues to separate words.
	runes := []rune(strings.ToLower(query))
	for i, r := range runes {
		decimal := r == '.' && i > 0 && i+1 < len(runes) && unicode.IsNumber(runes[i-1]) && unicode.IsNumber(runes[i+1])
		if !unicode.IsLetter(r) && !unicode.IsNumber(r) && r != '-' && r != '_' && !decimal {
			runes[i] = ' '
		}
	}
	words := []string{}
	for _, word := range strings.Fields(string(runes)) {
		if skipFiller && (word == "how" || word == "to") {
			continue
		}
		if !slices.Contains(words, word) {
			words = append(words, word)
		}
	}
	return words
}
