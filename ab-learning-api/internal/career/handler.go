package career

import (
	"errors"
	"net/http"

	"github.com/ablearning/api/internal/platform"
)

type Handler struct{ svc *Service }

func NewHandler(svc *Service) *Handler { return &Handler{svc: svc} }

func (h *Handler) RegisterRoutes(mux *http.ServeMux, protected func(http.Handler) http.Handler) {
	mux.Handle("GET /api/v1/career-paths", protected(http.HandlerFunc(h.list)))
	mux.Handle("GET /api/v1/career-paths/{id}", protected(http.HandlerFunc(h.detail)))
}

func (h *Handler) list(w http.ResponseWriter, r *http.Request) {
	uid, ok := platform.UserIDFromContext(r.Context())
	if !ok {
		platform.WriteError(w, platform.ErrUnauthorized)
		return
	}
	items, err := h.svc.List(r.Context(), uid)
	if err != nil {
		platform.WriteError(w, err)
		return
	}
	platform.WriteJSON(w, http.StatusOK, map[string]any{"items": items})
}

func (h *Handler) detail(w http.ResponseWriter, r *http.Request) {
	uid, ok := platform.UserIDFromContext(r.Context())
	if !ok {
		platform.WriteError(w, platform.ErrUnauthorized)
		return
	}
	id, err := platform.ParseID(r.PathValue("id"), "career path")
	if err != nil {
		platform.WriteError(w, err)
		return
	}
	p, err := h.svc.Detail(r.Context(), uid, id)
	if err != nil {
		if errors.Is(err, ErrNotFound) {
			err = platform.ErrNotFound(err.Error())
		}
		platform.WriteError(w, err)
		return
	}
	platform.WriteJSON(w, http.StatusOK, p)
}
