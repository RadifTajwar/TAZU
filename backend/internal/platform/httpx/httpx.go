// Package httpx holds small JSON helpers shared by every module's handlers.
package httpx

import (
	"encoding/json"
	"errors"
	"net/http"
	"strconv"

	"github.com/go-chi/chi/v5"
)

type ErrorBody struct {
	Error string `json:"error"`
}

func JSON(w http.ResponseWriter, status int, v any) {
	w.Header().Set("Content-Type", "application/json")
	w.WriteHeader(status)
	if v != nil {
		_ = json.NewEncoder(w).Encode(v)
	}
}

func Error(w http.ResponseWriter, status int, msg string) {
	JSON(w, status, ErrorBody{Error: msg})
}

// Decode reads a JSON body into v, rejecting unknown fields.
func Decode(r *http.Request, v any) error {
	dec := json.NewDecoder(http.MaxBytesReader(nil, r.Body, 1<<20))
	dec.DisallowUnknownFields()
	if err := dec.Decode(v); err != nil {
		return errors.New("invalid JSON body: " + err.Error())
	}
	return nil
}

// IDParam parses a uint64 URL parameter such as {id}.
func IDParam(r *http.Request, name string) (uint64, error) {
	return strconv.ParseUint(chi.URLParam(r, name), 10, 64)
}

// AppError carries an HTTP status with a message, so services can signal 404/409 etc.
type AppError struct {
	Status int
	Msg    string
}

func (e *AppError) Error() string { return e.Msg }

func NewError(status int, msg string) error { return &AppError{Status: status, Msg: msg} }

// Fail writes err as JSON, using its status when it is an *AppError.
func Fail(w http.ResponseWriter, err error) {
	var ae *AppError
	if errors.As(err, &ae) {
		Error(w, ae.Status, ae.Msg)
		return
	}
	Error(w, http.StatusInternalServerError, "internal error")
}
