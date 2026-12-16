// Package notifications sends push notifications (FCM) to riders and drivers.
package notifications

import (
	"context"
	"log/slog"
)

// TokenStore looks up a user's device push token.
type TokenStore interface {
	FCMToken(ctx context.Context, userID uint64) (string, error)
}

// Sender delivers a message to a device token.
type Sender interface {
	Send(ctx context.Context, token string, msg Message) error
}

type Message struct {
	Title string
	Body  string
	Data  map[string]string
}

type Service struct {
	tokens TokenStore
	sender Sender
}

func NewService(tokens TokenStore, sender Sender) *Service {
	return &Service{tokens: tokens, sender: sender}
}

// Notify pushes msg to userID. Failures are logged, not returned: a missed push
// must never fail a ride operation, since the WebSocket channel carries the same event.
func (s *Service) Notify(ctx context.Context, userID uint64, msg Message) {
	token, err := s.tokens.FCMToken(ctx, userID)
	if err != nil || token == "" {
		return
	}
	if err := s.sender.Send(ctx, token, msg); err != nil {
		slog.Warn("push failed", "user", userID, "err", err)
	}
}

// LogSender prints pushes instead of sending them. Used when FCM isn't configured.
type LogSender struct{}

func (LogSender) Send(_ context.Context, token string, msg Message) error {
	slog.Info("push (dev, not sent)", "token", token, "title", msg.Title, "body", msg.Body, "data", msg.Data)
	return nil
}
