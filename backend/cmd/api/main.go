// Command api runs the TAZU backend.
package main

import (
	"context"
	"errors"
	"log/slog"
	"net/http"
	"os"
	"os/signal"
	"syscall"
	"time"

	"tazu/backend/internal/config"
	"tazu/backend/internal/platform/cache"
	"tazu/backend/internal/platform/database"
	"tazu/backend/internal/server"
	"tazu/backend/migrations"
)

func main() {
	if err := run(); err != nil {
		slog.Error("fatal", "err", err)
		os.Exit(1)
	}
}

func run() error {
	cfg := config.Load()
	slog.SetDefault(slog.New(slog.NewTextHandler(os.Stdout, nil)))

	if !cfg.IsDev() && (cfg.JWTSecret == "change-me" || cfg.DevOTPCode != "") {
		return errors.New("set JWT_SECRET and unset DEV_OTP_CODE outside development")
	}

	db, err := database.Open(cfg.MySQLDSN, cfg.IsDev())
	if err != nil {
		return err
	}
	if cfg.MigrateOnStart {
		if err := database.Migrate(db, migrations.FS); err != nil {
			return err
		}
		slog.Info("migrations applied")
	}

	rdb, err := cache.Open(cfg.RedisAddr, cfg.RedisPassword, cfg.RedisDB)
	if err != nil {
		return err
	}
	defer rdb.Close()

	srv := &http.Server{
		Addr:              cfg.HTTPAddr,
		Handler:           server.New(cfg, db, rdb),
		ReadHeaderTimeout: 10 * time.Second,
	}

	ctx, stop := signal.NotifyContext(context.Background(), os.Interrupt, syscall.SIGTERM)
	defer stop()

	errCh := make(chan error, 1)
	go func() {
		slog.Info("listening", "addr", cfg.HTTPAddr, "env", cfg.Env)
		errCh <- srv.ListenAndServe()
	}()

	select {
	case err := <-errCh:
		if !errors.Is(err, http.ErrServerClosed) {
			return err
		}
	case <-ctx.Done():
		slog.Info("shutting down")
	}
	shutdownCtx, cancel := context.WithTimeout(context.Background(), 10*time.Second)
	defer cancel()
	return srv.Shutdown(shutdownCtx)
}
