package collections

import "testing"

func TestAutomaticMedia(t *testing.T) {
	old, current, poster := Photo{root, "old"}, Photo{update, "current"}, Photo{update, "poster"}
	m := Media{Photos: []Photo{current, old}, Posters: []Photo{poster}}
	for _, want := range []Photo{current, old, poster, {}} {
		got, video := m.Select(nil)
		if got != want || video != (want == poster) {
			t.Errorf("got %v video %t want %v", got, video, want)
		}
		if len(m.Photos) > 0 {
			m.Photos = m.Photos[1:]
		} else {
			m.Posters = nil
		}
	}
}

func TestSelectedPhotoIdentity(t *testing.T) {
	selected := Photo{root, "favourite"}
	first := Photo{update, "new"}
	m := Media{Photos: []Photo{first, {update, "favourite"}, {root, "other"}, selected}}
	if got, video := m.Select(&selected); got != selected || video {
		t.Fatal("lost exact historical selection after reorder")
	}
	m.Photos[3] = Photo{root, "replacement"}
	if got, video := m.Select(&selected); got != first || video {
		t.Fatal("substituted a different source or attachment")
	}
}
