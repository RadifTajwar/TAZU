// Package realtime keeps WebSocket connections per user and pushes events to them.
//
// The hub is in-memory, so it works for a single API instance. To run several
// instances, fan events out through Redis pub/sub (publish on "user:<id>" and
// have every instance forward to its local connections).
package realtime

import (
	"context"
	"encoding/json"
	"log/slog"
	"net/http"
	"sync"
	"time"

	"github.com/gorilla/websocket"
)

// Event is the envelope for every message in both directions.
type Event struct {
	Type string          `json:"type"`
	Data json.RawMessage `json:"data,omitempty"`
}

// NewEvent marshals data into an Event.
func NewEvent(typ string, data any) Event {
	b, _ := json.Marshal(data)
	return Event{Type: typ, Data: b}
}

// Handler processes an event a client sent.
type Handler func(ctx context.Context, userID uint64, role string, ev Event)

type client struct {
	userID uint64
	role   string
	conn   *websocket.Conn
	send   chan Event
}

type Hub struct {
	mu       sync.RWMutex
	clients  map[uint64]map[*client]struct{}
	handlers map[string]Handler
	upgrader websocket.Upgrader
}

func NewHub() *Hub {
	return &Hub{
		clients:  make(map[uint64]map[*client]struct{}),
		handlers: make(map[string]Handler),
		upgrader: websocket.Upgrader{
			ReadBufferSize:  1024,
			WriteBufferSize: 1024,
			// Mobile apps send no Origin header; tighten this if a web client is added.
			CheckOrigin: func(r *http.Request) bool { return true },
		},
	}
}

// On registers a handler for an inbound event type, e.g. "driver.location".
func (h *Hub) On(typ string, fn Handler) {
	h.mu.Lock()
	h.handlers[typ] = fn
	h.mu.Unlock()
}

// SendToUser delivers ev to every open connection of userID. It never blocks.
func (h *Hub) SendToUser(userID uint64, ev Event) {
	h.mu.RLock()
	defer h.mu.RUnlock()
	for c := range h.clients[userID] {
		select {
		case c.send <- ev:
		default:
			slog.Warn("realtime: dropping event, client buffer full", "user", userID, "type", ev.Type)
		}
	}
}

// Serve upgrades the request; the caller has already authenticated userID.
func (h *Hub) Serve(w http.ResponseWriter, r *http.Request, userID uint64, role string) {
	conn, err := h.upgrader.Upgrade(w, r, nil)
	if err != nil {
		return
	}
	c := &client{userID: userID, role: role, conn: conn, send: make(chan Event, 32)}
	h.add(c)
	go h.writeLoop(c)
	h.readLoop(c)
}

func (h *Hub) add(c *client) {
	h.mu.Lock()
	defer h.mu.Unlock()
	if h.clients[c.userID] == nil {
		h.clients[c.userID] = make(map[*client]struct{})
	}
	h.clients[c.userID][c] = struct{}{}
}

func (h *Hub) remove(c *client) {
	h.mu.Lock()
	defer h.mu.Unlock()
	if set, ok := h.clients[c.userID]; ok {
		if _, ok := set[c]; ok {
			delete(set, c)
			close(c.send)
		}
		if len(set) == 0 {
			delete(h.clients, c.userID)
		}
	}
}

const (
	pongWait   = 60 * time.Second
	pingPeriod = 50 * time.Second
	writeWait  = 10 * time.Second
)

func (h *Hub) readLoop(c *client) {
	defer func() {
		h.remove(c)
		_ = c.conn.Close()
	}()
	c.conn.SetReadLimit(4096)
	_ = c.conn.SetReadDeadline(time.Now().Add(pongWait))
	c.conn.SetPongHandler(func(string) error {
		return c.conn.SetReadDeadline(time.Now().Add(pongWait))
	})
	for {
		var ev Event
		if err := c.conn.ReadJSON(&ev); err != nil {
			return
		}
		h.mu.RLock()
		fn := h.handlers[ev.Type]
		h.mu.RUnlock()
		if fn == nil {
			continue
		}
		ctx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
		fn(ctx, c.userID, c.role, ev)
		cancel()
	}
}

func (h *Hub) writeLoop(c *client) {
	ticker := time.NewTicker(pingPeriod)
	defer func() {
		ticker.Stop()
		_ = c.conn.Close()
	}()
	for {
		select {
		case ev, ok := <-c.send:
			_ = c.conn.SetWriteDeadline(time.Now().Add(writeWait))
			if !ok {
				_ = c.conn.WriteMessage(websocket.CloseMessage, nil)
				return
			}
			if err := c.conn.WriteJSON(ev); err != nil {
				return
			}
		case <-ticker.C:
			_ = c.conn.SetWriteDeadline(time.Now().Add(writeWait))
			if err := c.conn.WriteMessage(websocket.PingMessage, nil); err != nil {
				return
			}
		}
	}
}
