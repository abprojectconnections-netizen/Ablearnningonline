package tutor

import (
	"errors"
	"net/http"
	"strings"
	"time"

	"github.com/ablearning/api/internal/platform"
)

// MessagesPerMinute caps how often one learner can ask.
const MessagesPerMinute = 20

type Handler struct {
	svc   *Service
	limit func(http.Handler) http.Handler
}

func NewHandler(svc *Service) *Handler {
	return &Handler{svc: svc, limit: platform.RateLimitByUser(MessagesPerMinute, time.Minute)}
}

func (h *Handler) RegisterRoutes(mux *http.ServeMux, protected func(http.Handler) http.Handler) {
	mux.Handle("POST /api/v1/ai/tutor", protected(h.limit(http.HandlerFunc(h.ask))))
}

type askRequest struct {
	Message string `json:"message"`
	Action  string `json:"action"`
}

func (h *Handler) ask(w http.ResponseWriter, r *http.Request) {
	userID, ok := platform.UserIDFromContext(r.Context())
	if !ok {
		platform.WriteError(w, platform.ErrUnauthorized)
		return
	}
	var req askRequest
	if err := platform.DecodeJSON(r, &req); err != nil {
		platform.WriteError(w, err)
		return
	}
	ans, err := h.svc.Ask(r.Context(), userID, req.Message, req.Action)
	if errors.Is(err, ErrValidation) {
		platform.WriteError(w, platform.ErrValidation(strings.TrimPrefix(err.Error(), ErrValidation.Error()+": ")))
		return
	}
	if err != nil {
		platform.WriteError(w, err)
		return
	}
	platform.WriteJSON(w, http.StatusOK, ans)
}
