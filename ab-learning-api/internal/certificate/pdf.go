package certificate

import (
	_ "embed"
	"fmt"
	"time"

	"github.com/go-pdf/fpdf"
)

// AB Cert Sans is Sarabun (SIL OFL 1.1, see fonts/) with raised tone marks
// added, so Thai prints as written. The built-in PDF fonts are Latin-1 only.
var (
	//go:embed fonts/ABCertSans-Regular.ttf
	certRegular []byte
	//go:embed fonts/ABCertSans-Bold.ttf
	certBold []byte
)

var thaiMonths = [...]string{"มกราคม", "กุมภาพันธ์", "มีนาคม", "เมษายน", "พฤษภาคม", "มิถุนายน",
	"กรกฎาคม", "สิงหาคม", "กันยายน", "ตุลาคม", "พฤศจิกายน", "ธันวาคม"}

// issuedDates formats the issue date in Thai (Buddhist Era) and English.
func issuedDates(iso string) (th, en string) {
	t, err := time.Parse("2006-01-02T15:04:05Z", iso)
	if err != nil {
		return iso, iso
	}
	t = t.In(time.FixedZone("ICT", 7*3600))
	return fmt.Sprintf("%d %s %d", t.Day(), thaiMonths[t.Month()-1], t.Year()+543), t.Format("2 January 2006")
}

func renderCertificate(record Record) (*fpdf.Fpdf, error) {
	d := fpdf.New("L", "mm", "A4", "")
	d.AddUTF8FontFromBytes("CertSans", "", certRegular)
	d.AddUTF8FontFromBytes("CertSans", "B", certBold)
	if err := d.Error(); err != nil {
		return nil, err
	}
	d.SetTitle("AB LEARNING Certificate", true)
	d.SetAutoPageBreak(false, 0)
	d.AddPage()

	d.SetDrawColor(22, 101, 52)
	d.SetLineWidth(1.5)
	d.Rect(12, 12, 273, 186, "D")
	d.SetLineWidth(0.4)
	d.Rect(16, 16, 265, 178, "D")

	center := func(size float64, style string, h float64, text string) {
		d.SetFont("CertSans", style, size)
		d.CellFormat(0, h, raiseThaiTones(text), "", 1, "C", false, 0, "")
	}
	d.SetY(28)
	d.SetTextColor(22, 101, 52)
	center(28, "B", 14, "ประกาศนียบัตร")
	center(14, "B", 8, "CERTIFICATE OF COMPLETION")
	d.Ln(10)
	d.SetTextColor(45, 55, 72)
	center(14, "", 8, "ขอรับรองว่าได้เรียนจบหลักสูตร")
	center(11, "", 6, "This certifies successful completion of")
	d.Ln(6)
	d.SetFont("CertSans", "B", 24)
	d.SetTextColor(17, 24, 39)
	d.SetX(30)
	d.MultiCell(237, 13, raiseThaiTones(record.CourseName), "", "C", false)
	d.Ln(8)

	th, en := issuedDates(record.IssuedAt)
	d.SetTextColor(45, 55, 72)
	center(13, "", 8, "ออกให้ ณ วันที่ "+th)
	center(11, "", 6, "Issued "+en)
	d.Ln(4)
	center(11, "", 6, "รหัสประกาศนียบัตร / Certificate code: "+record.CertificateCode)

	d.SetY(170)
	d.SetTextColor(22, 101, 52)
	center(14, "B", 8, "AB LEARNING")
	return d, d.Error()
}
