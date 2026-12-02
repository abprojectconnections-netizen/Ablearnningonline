package settings

import (
	"errors"
	"net/http"
	"strconv"

	"github.com/ablearning/api/internal/platform"
)

type Handler struct{ svc *Service }

func NewHandler(svc *Service) *Handler { return &Handler{svc: svc} }

func (h *Handler) RegisterRoutes(mux *http.ServeMux, protected func(http.Handler) http.Handler) {
	admin := func(f http.HandlerFunc) http.Handler { return protected(platform.RequireRole("ADMIN")(f)) }
	mux.Handle("GET /api/v1/admin/settings", admin(h.list))
	mux.Handle("PUT /api/v1/admin/settings", admin(h.update))
	mux.Handle("GET /api/v1/admin/audit-logs", admin(h.audit))
	mux.HandleFunc("GET /api/v1/settings/public", h.public)
}

func (h *Handler) public(w http.ResponseWriter, r *http.Request) {
	platform.WriteJSON(w, http.StatusOK, h.svc.Public(r.Context()))
}

func (h *Handler) list(w http.ResponseWriter, r *http.Request) {
	items, err := h.svc.List(r.Context())
	if err != nil {
		platform.WriteError(w, err)
		return
	}
	platform.WriteJSON(w, http.StatusOK, map[string]any{"items": items})
}

func (h *Handler) update(w http.ResponseWriter, r *http.Request) {
	actor, _ := platform.UserIDFromContext(r.Context())
	var in map[string]any
	if err := platform.DecodeJSON(r, &in); err != nil {
		platform.WriteError(w, err)
		return
	}
	items, err := h.svc.Update(r.Context(), actor, in)
	if err != nil {
		if errors.Is(err, ErrInvalid) {
			err = platform.ErrValidation(err.Error())
		}
		platform.WriteError(w, err)
		return
	}
	platform.WriteJSON(w, http.StatusOK, map[string]any{"items": items})
}

func (h *Handler) audit(w http.ResponseWriter, r *http.Request) {
	q := r.URL.Query()
	limit, _ := strconv.Atoi(q.Get("limit"))
	before, _ := strconv.ParseInt(q.Get("before"), 10, 64)
	page, err := h.svc.Audit(r.Context(), q.Get("action"), before, limit)
	if err != nil {
		if errors.Is(err, ErrInvalid) {
			err = platform.ErrValidation("action filter is too long")
		}
		platform.WriteError(w, err)
		return
	}
	platform.WriteJSON(w, http.StatusOK, page)
}
