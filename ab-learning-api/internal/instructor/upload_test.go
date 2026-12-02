package instructor

import (
	"bytes"
	"mime/multipart"
	"net/http"
	"net/http/httptest"
	"testing"
)

func pngUpload(t *testing.T, size int) *http.Request {
	t.Helper()
	var body bytes.Buffer
	mw := multipart.NewWriter(&body)
	part, err := mw.CreateFormFile("file", "a.png")
	if err != nil {
		t.Fatal(err)
	}
	data := make([]byte, size)
	copy(data, "\x89PNG\r\n\x1a\n")
	_, _ = part.Write(data)
	_ = mw.Close()
	req := httptest.NewRequest(http.MethodPost, "/upload", &body)
	req.Header.Set("Content-Type", mw.FormDataContentType())
	return req
}

func TestUploadRespectsAdminLimit(t *testing.T) {
	u := Uploader{Dir: t.TempDir(), MaxVideo: 10 << 20, MaxImage: 5 << 20}

	if _, status, err := u.Save(httptest.NewRecorder(), pngUpload(t, 2<<20), "image"); err != nil || status != http.StatusCreated {
		t.Fatalf("no admin limit: status %d err %v", status, err)
	}

	u.Limit = func(*http.Request) int64 { return 1 << 20 }
	if _, status, _ := u.Save(httptest.NewRecorder(), pngUpload(t, 2<<20), "image"); status != http.StatusRequestEntityTooLarge {
		t.Fatalf("admin limit 1 MB: status %d", status)
	}

	// The admin limit can only lower the server ceiling, never raise it.
	u.Limit = func(*http.Request) int64 { return 2048 << 20 }
	if _, status, _ := u.Save(httptest.NewRecorder(), pngUpload(t, 6<<20), "image"); status != http.StatusRequestEntityTooLarge {
		t.Fatalf("server ceiling 5 MB: status %d", status)
	}
}
