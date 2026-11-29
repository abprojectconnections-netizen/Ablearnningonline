package portfolio

import (
	"errors"
	"net/http"

	"github.com/ablearning/api/internal/platform"
)

type Handler struct{ svc *Service }

func NewHandler(svc *Service) *Handler { return &Handler{svc: svc} }

func (h *Handler) RegisterRoutes(mux *http.ServeMux, protected func(http.Handler) http.Handler) {
	p := func(f http.HandlerFunc) http.Handler { return protected(f) }
	mux.Handle("GET /api/v1/me/portfolio", p(h.get))
	mux.Handle("PUT /api/v1/me/portfolio", p(h.saveProfile))
	mux.Handle("POST /api/v1/me/portfolio/projects", p(h.addProject))
	mux.Handle("PUT /api/v1/me/portfolio/projects/{id}", p(h.updateProject))
	mux.Handle("DELETE /api/v1/me/portfolio/projects/{id}", p(h.deleteProject))
}

func mapError(err error) error {
	switch {
	case errors.Is(err, ErrInvalid):
		return platform.ErrValidation("check lengths, a title, at most 10 tags, an http(s) link and at most 30 projects")
	case errors.Is(err, ErrNotFound):
		return platform.ErrNotFound(err.Error())
	default:
		return err
	}
}

func write(w http.ResponseWriter, status int, out Portfolio, err error) {
	if err != nil {
		platform.WriteError(w, mapError(err))
		return
	}
	platform.WriteJSON(w, status, out)
}

func user(w http.ResponseWriter, r *http.Request) (int64, bool) {
	id, ok := platform.UserIDFromContext(r.Context())
	if !ok {
		platform.WriteError(w, platform.ErrUnauthorized)
	}
	return id, ok
}

func projectID(w http.ResponseWriter, r *http.Request) (int64, bool) {
	id, err := platform.ParseID(r.PathValue("id"), "project")
	if err != nil {
		platform.WriteError(w, err)
		return 0, false
	}
	return id, true
}

func (h *Handler) get(w http.ResponseWriter, r *http.Request) {
	uid, ok := user(w, r)
	if !ok {
		return
	}
	out, err := h.svc.Get(r.Context(), uid)
	write(w, http.StatusOK, out, err)
}

func (h *Handler) saveProfile(w http.ResponseWriter, r *http.Request) {
	uid, ok := user(w, r)
	if !ok {
		return
	}
	var in ProfileInput
	if err := platform.DecodeJSON(r, &in); err != nil {
		platform.WriteError(w, err)
		return
	}
	out, err := h.svc.SaveProfile(r.Context(), uid, in)
	write(w, http.StatusOK, out, err)
}

func (h *Handler) addProject(w http.ResponseWriter, r *http.Request) {
	uid, ok := user(w, r)
	if !ok {
		return
	}
	var in ProjectInput
	if err := platform.DecodeJSON(r, &in); err != nil {
		platform.WriteError(w, err)
		return
	}
	out, err := h.svc.AddProject(r.Context(), uid, in)
	write(w, http.StatusCreated, out, err)
}

func (h *Handler) updateProject(w http.ResponseWriter, r *http.Request) {
	uid, ok := user(w, r)
	if !ok {
		return
	}
	id, ok := projectID(w, r)
	if !ok {
		return
	}
	var in ProjectInput
	if err := platform.DecodeJSON(r, &in); err != nil {
		platform.WriteError(w, err)
		return
	}
	out, err := h.svc.UpdateProject(r.Context(), uid, id, in)
	write(w, http.StatusOK, out, err)
}

func (h *Handler) deleteProject(w http.ResponseWriter, r *http.Request) {
	uid, ok := user(w, r)
	if !ok {
		return
	}
	id, ok := projectID(w, r)
	if !ok {
		return
	}
	out, err := h.svc.DeleteProject(r.Context(), uid, id)
	write(w, http.StatusOK, out, err)
}
