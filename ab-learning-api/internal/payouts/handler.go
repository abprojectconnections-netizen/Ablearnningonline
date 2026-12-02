package payouts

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
	mux.Handle("GET /api/v1/admin/payouts", admin(h.list))
	mux.Handle("POST /api/v1/admin/payouts/run", admin(h.run))
	mux.Handle("POST /api/v1/admin/payouts/{id}/paid", admin(h.paid))
}

func fail(w http.ResponseWriter, err error) {
	switch {
	case errors.Is(err, ErrInvalid):
		platform.WriteError(w, platform.ErrValidation(err.Error()))
	case errors.Is(err, ErrNotFound):
		platform.WriteError(w, platform.ErrNotFound(err.Error()))
	case errors.Is(err, ErrState), errors.Is(err, ErrBusy):
		platform.WriteError(w, platform.NewAppError(http.StatusConflict, "CONFLICT", err.Error()))
	default:
		platform.WriteError(w, err)
	}
}

func (h *Handler) list(w http.ResponseWriter, r *http.Request) {
	limit, _ := strconv.Atoi(r.URL.Query().Get("limit"))
	items, err := h.svc.List(r.Context(), r.URL.Query().Get("status"), limit)
	if err != nil {
		fail(w, err)
		return
	}
	platform.WriteJSON(w, http.StatusOK, map[string]any{"items": items})
}

func (h *Handler) run(w http.ResponseWriter, r *http.Request) {
	uid, _ := platform.UserIDFromContext(r.Context())
	var in RunRequest
	if err := platform.DecodeJSON(r, &in); err != nil {
		platform.WriteError(w, platform.ErrValidation("invalid request body"))
		return
	}
	res, err := h.svc.Run(r.Context(), uid, in)
	if err != nil {
		fail(w, err)
		return
	}
	platform.WriteJSON(w, http.StatusOK, res)
}

func (h *Handler) paid(w http.ResponseWriter, r *http.Request) {
	uid, _ := platform.UserIDFromContext(r.Context())
	id, err := platform.ParseID(r.PathValue("id"), "payout")
	if err != nil {
		platform.WriteError(w, err)
		return
	}
	var in MarkPaidRequest
	if err := platform.DecodeJSON(r, &in); err != nil {
		platform.WriteError(w, platform.ErrValidation("invalid request body"))
		return
	}
	p, err := h.svc.MarkPaid(r.Context(), uid, id, in)
	if err != nil {
		fail(w, err)
		return
	}
	platform.WriteJSON(w, http.StatusOK, p)
}
