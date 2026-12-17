package driverdocs

import (
	"crypto/rand"
	"encoding/hex"
	"errors"
	"io"
	"os"
	"path/filepath"
	"regexp"
)

// FileStore keeps the uploaded pictures. DiskStore is enough for one server;
// swap in object storage (S3, R2) before running more than one.
type FileStore interface {
	// Put saves r under a new key and returns it.
	Put(r io.Reader, ext string) (key string, err error)
	Open(key string) (io.ReadCloser, error)
	Delete(key string) error
}

// DiskStore saves files in a directory on this machine.
type DiskStore struct{ Dir string }

var keyRe = regexp.MustCompile(`^[0-9a-f]{32}\.[a-z]{2,4}$`)

func (s DiskStore) Put(r io.Reader, ext string) (string, error) {
	if err := os.MkdirAll(s.Dir, 0o750); err != nil {
		return "", err
	}
	b := make([]byte, 16)
	if _, err := rand.Read(b); err != nil {
		return "", err
	}
	key := hex.EncodeToString(b) + "." + ext
	f, err := os.OpenFile(filepath.Join(s.Dir, key), os.O_WRONLY|os.O_CREATE|os.O_EXCL, 0o640)
	if err != nil {
		return "", err
	}
	if _, err := io.Copy(f, r); err != nil {
		f.Close()
		os.Remove(f.Name())
		return "", err
	}
	return key, f.Close()
}

func (s DiskStore) Open(key string) (io.ReadCloser, error) {
	if !keyRe.MatchString(key) {
		return nil, errors.New("bad file key")
	}
	return os.Open(filepath.Join(s.Dir, key))
}

func (s DiskStore) Delete(key string) error {
	if !keyRe.MatchString(key) {
		return errors.New("bad file key")
	}
	err := os.Remove(filepath.Join(s.Dir, key))
	if errors.Is(err, os.ErrNotExist) {
		return nil
	}
	return err
}
