package talent

import (
	"errors"
	"net/http"
	"strconv"
	"time"

	"github.com/ablearning/api/internal/platform"
)

// ShortlistWritesPerMinute caps shortlist changes per employer account.
const ShortlistWritesPerMinute = 60

type Handler struct{ svc *Service }

func NewHandler(svc *Service) *Handler { return &Handler{svc: svc} }

func (h *Handler) RegisterRoutes(mux *http.ServeMux, protected func(http.Handler) http.Handler) {
	employer := func(f http.Handler) http.Handler {
		return protected(platform.RequireRole("EMPLOYER")(f))
	}
	writes := platform.RateLimitByUser(ShortlistWritesPerMinute, time.Minute)
	mux.Handle("GET /api/v1/employer/talent", employer(http.HandlerFunc(h.search)))
	mux.Handle("PUT /api/v1/employer/talent/{userId}/shortlist", employer(writes(http.HandlerFunc(h.add))))
	mux.Handle("DELETE /api/v1/employer/talent/{userId}/shortlist", employer(writes(http.HandlerFunc(h.remove))))
}

func fail(w http.ResponseWriter, err error) {
	switch {
	case errors.Is(err, ErrNotEmployer):
		platform.WriteError(w, platform.Forbidden(err.Error()))
	case errors.Is(err, ErrNotFound):
		platform.WriteError(w, platform.ErrNotFound(err.Error()))
	default:
		platform.WriteError(w, err)
	}
}

func (h *Handler) search(w http.ResponseWriter, r *http.Request) {
	uid, ok := platform.UserIDFromContext(r.Context())
	if !ok {
		platform.WriteError(w, platform.ErrUnauthorized)
		return
	}
	v := r.URL.Query()
	limit, _ := strconv.Atoi(v.Get("limit"))
	offset, _ := strconv.Atoi(v.Get("offset"))
	page, err := h.svc.Search(r.Context(), uid, Query{
		Text: v.Get("q"), Skill: v.Get("skill"), Shortlist: v.Get("shortlisted") == "true",
		Limit: limit, Offset: offset,
	})
	if err != nil {
		fail(w, err)
		return
	}
	platform.WriteJSON(w, http.StatusOK, page)
}

func (h *Handler) set(w http.ResponseWriter, r *http.Request, on bool) {
	uid, ok := platform.UserIDFromContext(r.Context())
	if !ok {
		platform.WriteError(w, platform.ErrUnauthorized)
		return
	}
	candidate, err := platform.ParseID(r.PathValue("userId"), "userId")
	if err != nil {
		platform.WriteError(w, err)
		return
	}
	if err := h.svc.Shortlist(r.Context(), uid, candidate, on); err != nil {
		fail(w, err)
		return
	}
	platform.WriteJSON(w, http.StatusOK, map[string]bool{"shortlisted": on})
}

func (h *Handler) add(w http.ResponseWriter, r *http.Request)    { h.set(w, r, true) }
func (h *Handler) remove(w http.ResponseWriter, r *http.Request) { h.set(w, r, false) }
