// LEGACY — not used by the API (owner decision 8 Dec 2026: kept, marked).
// This in-memory Controller/Service/Repository was an early mock and is not
// wired into cmd/api. The live certificate code is http_handler.go +
// sql_repository.go. Do not build on this file.

package certificate

type Repository struct {
	certificates map[string]Certificate
}

func NewRepository() *Repository {
	return &Repository{certificates: map[string]Certificate{}}
}

func (r *Repository) Save(c Certificate) {
	r.certificates[c.ID] = c
}

func (r *Repository) Get(id string) (Certificate, bool) {
	c, ok := r.certificates[id]
	return c, ok
}

func (r *Repository) List() []Certificate {
	items := make([]Certificate, 0, len(r.certificates))
	for _, c := range r.certificates {
		items = append(items, c)
	}
	return items
}
