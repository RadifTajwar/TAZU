package notifications

import (
	"context"
	"errors"
)

// FCMSender is a placeholder for Firebase Cloud Messaging.
//
// To enable it:
//  1. go get firebase.google.com/go/v4
//  2. In NewFCMSender, build the app with
//     firebase.NewApp(ctx, &firebase.Config{ProjectID: projectID}, option.WithCredentialsFile(credentialsFile))
//     and keep app.Messaging(ctx) on the struct.
//  3. In Send, call client.Send(ctx, &messaging.Message{Token: token,
//     Notification: &messaging.Notification{Title: msg.Title, Body: msg.Body}, Data: msg.Data}).
type FCMSender struct {
	credentialsFile string
	projectID       string
}

func NewFCMSender(credentialsFile, projectID string) *FCMSender {
	return &FCMSender{credentialsFile: credentialsFile, projectID: projectID}
}

func (f *FCMSender) Send(ctx context.Context, token string, msg Message) error {
	return errors.New("FCM sender not implemented yet; see fcm.go")
}
