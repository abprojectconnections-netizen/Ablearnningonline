package certificate

import (
	"bytes"
	"database/sql"
	"errors"
	"fmt"
	"net/http"
	"strconv"

	"github.com/ablearning/api/internal/platform"
)

type HTTPHandler struct {
	repository *SQLRepository
}

func NewHTTPHandler(repository *SQLRepository) *HTTPHandler {
	return &HTTPHandler{repository: repository}
}

func (h *HTTPHandler) RegisterRoutes(mux *http.ServeMux, protected func(http.Handler) http.Handler) {
	mux.Handle("GET /api/v1/certificates", protected(http.HandlerFunc(h.list)))
	mux.Handle("GET /api/v1/certificates/{id}/download", protected(http.HandlerFunc(h.download)))
}

func (h *HTTPHandler) list(w http.ResponseWriter, r *http.Request) {
	userID, ok := platform.UserIDFromContext(r.Context())
	if !ok {
		platform.WriteError(w, platform.ErrUnauthorized)
		return
	}
	records, err := h.repository.ListForUser(r.Context(), userID)
	if err != nil {
		platform.WriteError(w, err)
		return
	}
	platform.WriteJSON(w, http.StatusOK, records)
}

func (h *HTTPHandler) download(w http.ResponseWriter, r *http.Request) {
	userID, ok := platform.UserIDFromContext(r.Context())
	if !ok {
		platform.WriteError(w, platform.ErrUnauthorized)
		return
	}
	certificateID, err := strconv.ParseInt(r.PathValue("id"), 10, 64)
	if err != nil || certificateID <= 0 {
		platform.WriteError(w, platform.ErrValidation("Certificate ID must be a positive integer."))
		return
	}
	record, err := h.repository.GetForUser(r.Context(), userID, certificateID)
	if errors.Is(err, sql.ErrNoRows) {
		platform.WriteError(w, platform.ErrNotFound("Certificate could not be found."))
		return
	}
	if err != nil {
		platform.WriteError(w, err)
		return
	}

	document, err := renderCertificate(record)
	if err != nil {
		platform.WriteError(w, fmt.Errorf("render certificate PDF: %w", err))
		return
	}

	var pdf bytes.Buffer
	if err := document.Output(&pdf); err != nil {
		platform.WriteError(w, fmt.Errorf("render certificate PDF: %w", err))
		return
	}
	w.Header().Set("Content-Type", "application/pdf")
	w.Header().Set("Content-Disposition", fmt.Sprintf("attachment; filename=certificate-%d.pdf", record.ID))
	w.WriteHeader(http.StatusOK)
	_, _ = w.Write(pdf.Bytes())
}
