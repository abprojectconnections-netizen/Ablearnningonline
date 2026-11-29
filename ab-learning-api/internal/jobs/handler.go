package jobs

import (
	"errors"
	"net/http"
	"time"

	"github.com/ablearning/api/internal/platform"
)

type Handler struct {
	svc        *Service
	applyLimit func(http.Handler) http.Handler
}

func NewHandler(svc *Service) *Handler {
	return &Handler{svc: svc, applyLimit: platform.RateLimitByUser(ApplicationsMin, time.Minute)}
}

func (h *Handler) RegisterRoutes(mux *http.ServeMux, protected func(http.Handler) http.Handler) {
	mux.Handle("GET /api/v1/jobs", protected(http.HandlerFunc(h.list)))
	mux.Handle("GET /api/v1/jobs/{id}", protected(http.HandlerFunc(h.detail)))
	mux.Handle("POST /api/v1/jobs/{id}/apply", protected(h.applyLimit(http.HandlerFunc(h.apply))))
	mux.Handle("GET /api/v1/me/applications", protected(http.HandlerFunc(h.mine)))
}

func mapError(err error) error {
	switch {
	case errors.Is(err, ErrNotFound):
		return platform.ErrNotFound(err.Error())
	case errors.Is(err, ErrNoPortfolio):
		return platform.ErrValidation(err.Error())
	case errors.Is(err, ErrOwnJob):
		return platform.Forbidden(err.Error())
	case errors.Is(err, ErrClosed), errors.Is(err, ErrAlreadyIn):
		return platform.NewAppError(http.StatusConflict, "CONFLICT", err.Error())
	default:
		return err
	}
}

func (h *Handler) list(w http.ResponseWriter, r *http.Request) {
	uid, ok := platform.UserIDFromContext(r.Context())
	if !ok {
		platform.WriteError(w, platform.ErrUnauthorized)
		return
	}
	items, err := h.svc.List(r.Context(), uid, r.URL.Query().Get("q"))
	if err != nil {
		platform.WriteError(w, err)
		return
	}
	platform.WriteJSON(w, http.StatusOK, map[string]any{"items": items})
}

func (h *Handler) mine(w http.ResponseWriter, r *http.Request) {
	uid, ok := platform.UserIDFromContext(r.Context())
	if !ok {
		platform.WriteError(w, platform.ErrUnauthorized)
		return
	}
	items, err := h.svc.Mine(r.Context(), uid)
	if err != nil {
		platform.WriteError(w, err)
		return
	}
	platform.WriteJSON(w, http.StatusOK, map[string]any{"items": items})
}

func (h *Handler) withJob(w http.ResponseWriter, r *http.Request, status int, fn func(uid, id int64) (Job, error)) {
	uid, ok := platform.UserIDFromContext(r.Context())
	if !ok {
		platform.WriteError(w, platform.ErrUnauthorized)
		return
	}
	id, err := platform.ParseID(r.PathValue("id"), "job")
	if err != nil {
		platform.WriteError(w, err)
		return
	}
	j, err := fn(uid, id)
	if err != nil {
		platform.WriteError(w, mapError(err))
		return
	}
	platform.WriteJSON(w, status, j)
}

func (h *Handler) detail(w http.ResponseWriter, r *http.Request) {
	h.withJob(w, r, http.StatusOK, func(uid, id int64) (Job, error) { return h.svc.Detail(r.Context(), uid, id) })
}

func (h *Handler) apply(w http.ResponseWriter, r *http.Request) {
	h.withJob(w, r, http.StatusCreated, func(uid, id int64) (Job, error) { return h.svc.Apply(r.Context(), uid, id) })
}
