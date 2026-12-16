package api

import (
	"encoding/json"
	"slices"
	"strings"
	"unicode"
	"unicode/utf8"

	"social.craftsky/appview/internal/projectcatalog"
)

var searchEquivalenceGroups = projectcatalog.Current.EquivalenceGroups

type searchCorrectionWord struct {
	Concept  int    `json:"concept"`
	Position int    `json:"position"`
	Word     string `json:"word"`
	Before   string `json:"before"`
	After    string `json:"after"`
}

// buildSearchMatchingPlan recognizes approved phrases before removing filler.
// PostgreSQL remains responsible for field/query lexemes and English stemming.
func buildSearchMatchingPlan(query string) ([][]string, []searchCorrectionWord, map[int][]string) {
	// Keep decimal measurements intact so query and field lexemes agree (for
	// example 4.5mm). Other punctuation continues to separate words.
	runes := []rune(strings.ToLower(query))
	for i, r := range runes {
		decimal := r == '.' && i > 0 && i+1 < len(runes) && unicode.IsNumber(runes[i-1]) && unicode.IsNumber(runes[i+1])
		if !unicode.IsLetter(r) && !unicode.IsNumber(r) && r != '-' && r != '_' && !decimal {
			runes[i] = ' '
		}
	}
	words := strings.Fields(string(runes))
	concepts := make([][]string, 0, len(words))
	seen := map[string]int{}
	explicit := map[int][]string{}
	corrections := make([]searchCorrectionWord, 0)
	for i := 0; i < len(words); {
		alternatives := []string{words[i]}
		consumed := 1
		matchedIndex := -1
		for _, group := range searchEquivalenceGroups {
			for index, phrase := range group {
				parts := strings.Fields(phrase)
				if len(parts) <= len(words)-i && strings.Join(words[i:i+len(parts)], " ") == phrase {
					alternatives = group
					consumed = len(parts)
					matchedIndex = index
					break
				}
			}
			if matchedIndex >= 0 {
				break
			}
		}
		if matchedIndex >= 0 || (words[i] != "how" && words[i] != "to") {
			key := strings.Join(alternatives, "|")
			idx, exists := seen[key]
			if !exists {
				idx = len(concepts)
				seen[key] = idx
			}
			if matchedIndex >= 0 {
				literal := alternatives[matchedIndex]
				if slices.Contains(explicit[idx], literal) {
					i += consumed
					continue
				}
				explicit[idx] = append(explicit[idx], literal)
				slices.Sort(explicit[idx])
			}
			if !exists || matchedIndex >= 0 {
				original := words[i : i+consumed]
				// Deduplicate by the catalogue group, then put the literal
				// first for scoring without mutating the shared catalogue.
				if matchedIndex > 0 {
					alternatives = slices.Clone(alternatives)
					alternatives[0], alternatives[matchedIndex] = alternatives[matchedIndex], alternatives[0]
				}
				for j, word := range original {
					if utf8.RuneCountInString(word) >= 4 {
						corrections = append(corrections, searchCorrectionWord{Concept: idx, Position: j, Word: word, Before: strings.Join(original[:j], " "), After: strings.Join(original[j+1:], " ")})
					}
				}
				if !exists {
					concepts = append(concepts, alternatives)
				}
			}
		}
		i += consumed
	}
	return concepts, corrections, explicit
}

// Advanced All also accepts the words of a typed catalogue expression
// independently. An inferred synonym never gets this fallback.
func marshalSearchConcepts(concepts [][]string, explicit map[int][]string, all bool) []byte {
	plan := make([]any, len(concepts))
	for i, group := range concepts {
		plan[i] = group
		if len(explicit[i]) == 0 {
			continue
		}
		var words [][]string
		if all {
			for _, literal := range explicit[i] {
				if strings.Contains(literal, " ") {
					for _, word := range strings.Fields(literal) {
						words = append(words, []string{word})
					}
					break
				}
			}
		}
		if len(words) > 0 || len(explicit[i]) > 1 {
			entry := map[string]any{"alternatives": group, "explicit": explicit[i]}
			if len(words) > 0 {
				entry["allWords"] = words
			}
			plan[i] = entry
		}
	}
	raw, _ := json.Marshal(plan)
	return raw
}

// In Any mode only combine single-word equivalents, never adjacent words
// that could accidentally form a new phrase.
func groupAnySynonyms(words []string) []string {
	var out []string
	seen := map[int]int{}
	for _, word := range words {
		merged := false
		for i, group := range searchEquivalenceGroups {
			if !slices.Contains(group, strings.ToLower(word)) || strings.Contains(word, " ") {
				continue
			}
			if pos, ok := seen[i]; ok {
				out[pos] += " " + word
				merged = true
			} else {
				seen[i] = len(out)
			}
			break
		}
		if !merged {
			out = append(out, word)
		}
	}
	return out
}
