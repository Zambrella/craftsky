package collections

import "github.com/bluesky-social/indigo/atproto/syntax"

type Photo struct {
	Source syntax.ATURI
	Image  syntax.CID
}

// Media contains only audience-eligible media from updates of a single make.
// Photos and video posters are in descending publication order, then attachment order.
type Media struct {
	Photos  []Photo
	Posters []Photo
}

func (m Media) Select(choice *Photo) (selected Photo, video bool) {
	if choice != nil {
		for _, photo := range m.Photos {
			if photo == *choice {
				return photo, false
			}
		}
	}
	if len(m.Photos) > 0 {
		return m.Photos[0], false
	}
	if len(m.Posters) > 0 {
		return m.Posters[0], true
	}
	return Photo{}, false
}
