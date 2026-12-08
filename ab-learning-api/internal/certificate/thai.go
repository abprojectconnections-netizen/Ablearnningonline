package certificate

// Raised tone marks in the certificate font (see
// scripts/fonts/build_cert_font.py): U+F713..U+F717 are the raised forms
// of U+0E48..U+0E4C.
const raisedToneBase = 0xF713

func isThaiTone(r rune) bool { return r >= 0x0E48 && r <= 0x0E4C }

// isUpperVowel: marks that sit above the consonant, where a following tone
// mark must go higher (ั ิ ี ึ ื ็ ํ).
func isUpperVowel(r rune) bool {
	switch r {
	case 0x0E31, 0x0E34, 0x0E35, 0x0E36, 0x0E37, 0x0E47, 0x0E4D:
		return true
	}
	return false
}

// raiseThaiTones does the one piece of Thai shaping the PDF needs: a tone
// mark after an upper vowel (ที่, เริ่ม) or before SARA AM (น้ำ, whose ring
// sits on top) is swapped for its raised form so the two do not overlap.
// All other text is returned unchanged.
func raiseThaiTones(s string) string {
	rs := []rune(s)
	changed := false
	for i, r := range rs {
		if !isThaiTone(r) {
			continue
		}
		afterUpper := i > 0 && isUpperVowel(rs[i-1])
		beforeAm := i+1 < len(rs) && rs[i+1] == 0x0E33
		if afterUpper || beforeAm {
			rs[i] = raisedToneBase + (r - 0x0E48)
			changed = true
		}
	}
	if !changed {
		return s
	}
	return string(rs)
}
