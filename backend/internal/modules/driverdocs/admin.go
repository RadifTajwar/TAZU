package driverdocs

import (
	"crypto/subtle"
	"embed"
	"html/template"
	"net/http"
	"net/url"
	"strconv"
	"strings"

	"github.com/go-chi/chi/v5"

	"tazu/backend/internal/platform/httpx"
)

// AdminAuth guards the review pages and API with HTTP Basic auth. With an empty
// password the admin side is switched off.
func AdminAuth(user, password string) func(http.Handler) http.Handler {
	return func(next http.Handler) http.Handler {
		return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
			if password == "" {
				httpx.Error(w, http.StatusServiceUnavailable, "admin is off: set ADMIN_PASSWORD")
				return
			}
			u, p, ok := r.BasicAuth()
			if !ok || subtle.ConstantTimeCompare([]byte(u), []byte(user)) != 1 ||
				subtle.ConstantTimeCompare([]byte(p), []byte(password)) != 1 {
				w.Header().Set("WWW-Authenticate", `Basic realm="TAZU admin", charset="UTF-8"`)
				httpx.Error(w, http.StatusUnauthorized, "admin sign-in required")
				return
			}
			// The browser re-sends Basic credentials to any site's form that posts here,
			// so refuse changes that come from another site's page.
			if r.Method != http.MethodGet && r.Method != http.MethodHead {
				if origin := r.Header.Get("Origin"); origin != "" {
					if o, err := url.Parse(origin); err != nil || o.Host != r.Host {
						httpx.Error(w, http.StatusForbidden, "cross-site request refused")
						return
					}
				}
			}
			next.ServeHTTP(w, r)
		})
	}
}

// ---------------------------------------------------------------- JSON API (/api/v1/admin)

// AdminRoutes mounts under /api/v1/admin, behind AdminAuth.
//
//	GET  /drivers?status=in_review
//	GET  /drivers/{id}
//	POST /drivers/{id}/approve
//	POST /drivers/{id}/reject                       {"note": "..."}
//	POST /drivers/{id}/documents/{type}/approve
//	POST /drivers/{id}/documents/{type}/reject      {"reason": "..."}
//	GET  /files/{id}
func (h *Handler) AdminRoutes(r chi.Router) {
	r.Get("/drivers", func(w http.ResponseWriter, r *http.Request) {
		ds, err := h.svc.Drivers(r.Context(), r.URL.Query().Get("status"), 0)
		if err != nil {
			httpx.Fail(w, err)
			return
		}
		httpx.JSON(w, http.StatusOK, map[string]any{"drivers": ds})
	})
	r.Get("/drivers/{id}", func(w http.ResponseWriter, r *http.Request) {
		id, ok := userParam(w, r)
		if !ok {
			return
		}
		d, err := h.svc.Driver(r.Context(), id)
		if err != nil {
			httpx.Fail(w, err)
			return
		}
		httpx.JSON(w, http.StatusOK, d)
	})
	r.Post("/drivers/{id}/approve", h.adminJSON(func(r *http.Request, id uint64, _ map[string]string) error {
		return h.svc.Approve(r.Context(), id)
	}))
	r.Post("/drivers/{id}/reject", h.adminJSON(func(r *http.Request, id uint64, body map[string]string) error {
		return h.svc.Reject(r.Context(), id, body["note"])
	}))
	r.Post("/drivers/{id}/documents/{type}/approve", h.adminJSON(func(r *http.Request, id uint64, _ map[string]string) error {
		return h.svc.ReviewDocument(r.Context(), id, chi.URLParam(r, "type"), true, "")
	}))
	r.Post("/drivers/{id}/documents/{type}/reject", h.adminJSON(func(r *http.Request, id uint64, body map[string]string) error {
		return h.svc.ReviewDocument(r.Context(), id, chi.URLParam(r, "type"), false, body["reason"])
	}))
	r.Get("/files/{id}", func(w http.ResponseWriter, r *http.Request) { serveFile(w, r, h.svc, 0) })
}

func userParam(w http.ResponseWriter, r *http.Request) (uint64, bool) {
	id, err := strconv.ParseUint(chi.URLParam(r, "id"), 10, 64)
	if err != nil {
		httpx.Error(w, http.StatusBadRequest, "bad driver id")
		return 0, false
	}
	return id, true
}

func (h *Handler) adminJSON(fn func(r *http.Request, id uint64, body map[string]string) error) http.HandlerFunc {
	return func(w http.ResponseWriter, r *http.Request) {
		id, ok := userParam(w, r)
		if !ok {
			return
		}
		body := map[string]string{}
		if r.ContentLength != 0 {
			if err := httpx.Decode(r, &body); err != nil {
				httpx.Error(w, http.StatusBadRequest, err.Error())
				return
			}
		}
		if err := fn(r, id, body); err != nil {
			httpx.Fail(w, err)
			return
		}
		d, err := h.svc.Driver(r.Context(), id)
		if err != nil {
			httpx.Fail(w, err)
			return
		}
		httpx.JSON(w, http.StatusOK, d)
	}
}

// ---------------------------------------------------------------- review pages (/admin)

//go:embed templates/*.html
var templatesFS embed.FS

var pages = template.Must(template.New("").Funcs(template.FuncMap{
	"title": func(s string) string { return strings.ReplaceAll(s, "_", " ") },
}).ParseFS(templatesFS, "templates/*.html"))

// AdminPages mounts the review pages under /admin, behind AdminAuth.
func (h *Handler) AdminPages(r chi.Router) {
	r.Get("/", func(w http.ResponseWriter, r *http.Request) {
		status := r.URL.Query().Get("status")
		if !r.URL.Query().Has("status") {
			status = StatusInReview
		}
		ds, err := h.svc.Drivers(r.Context(), status, 0)
		if err != nil {
			httpx.Fail(w, err)
			return
		}
		render(w, "list.html", map[string]any{"Drivers": ds, "Status": status,
			"Statuses": []string{StatusInReview, StatusNew, StatusRejected, StatusApproved}})
	})
	r.Get("/drivers/{id}", func(w http.ResponseWriter, r *http.Request) {
		id, ok := userParam(w, r)
		if !ok {
			return
		}
		d, err := h.svc.Driver(r.Context(), id)
		if err != nil {
			httpx.Fail(w, err)
			return
		}
		render(w, "driver.html", map[string]any{"D": d, "Msg": r.URL.Query().Get("msg"), "Err": r.URL.Query().Get("err")})
	})
	r.Get("/files/{id}", func(w http.ResponseWriter, r *http.Request) { serveFile(w, r, h.svc, 0) })
	r.Post("/drivers/{id}/approve", h.adminForm(func(r *http.Request, id uint64) (string, error) {
		return "Driver approved.", h.svc.Approve(r.Context(), id)
	}))
	r.Post("/drivers/{id}/reject", h.adminForm(func(r *http.Request, id uint64) (string, error) {
		return "Driver rejected.", h.svc.Reject(r.Context(), id, r.PostFormValue("note"))
	}))
	r.Post("/drivers/{id}/documents/{type}/approve", h.adminForm(func(r *http.Request, id uint64) (string, error) {
		return "Document approved.", h.svc.ReviewDocument(r.Context(), id, chi.URLParam(r, "type"), true, "")
	}))
	r.Post("/drivers/{id}/documents/{type}/reject", h.adminForm(func(r *http.Request, id uint64) (string, error) {
		return "Document rejected.", h.svc.ReviewDocument(r.Context(), id, chi.URLParam(r, "type"), false, r.PostFormValue("reason"))
	}))
}

func (h *Handler) adminForm(fn func(r *http.Request, id uint64) (string, error)) http.HandlerFunc {
	return func(w http.ResponseWriter, r *http.Request) {
		id, ok := userParam(w, r)
		if !ok {
			return
		}
		msg, err := fn(r, id)
		q := url.Values{}
		if err != nil {
			q.Set("err", err.Error())
		} else {
			q.Set("msg", msg)
		}
		http.Redirect(w, r, "/admin/drivers/"+strconv.FormatUint(id, 10)+"?"+q.Encode(), http.StatusSeeOther)
	}
}

func render(w http.ResponseWriter, name string, data any) {
	w.Header().Set("Content-Type", "text/html; charset=utf-8")
	w.Header().Set("Cache-Control", "no-store")
	w.Header().Set("X-Frame-Options", "DENY")
	if err := pages.ExecuteTemplate(w, name, data); err != nil {
		http.Error(w, err.Error(), http.StatusInternalServerError)
	}
}
