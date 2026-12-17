// Command simdriver is a dev tool that plays a driver against a running API, so
// you can try the rider app with one phone. It signs in with the dev OTP
// (registering on first run), posts a trip from Jatrabari to Gulshan 1 via
// Chankharpul, and prints every event. With -accept it accepts each bid; with
// -drive it then starts the trip, picks the rider up and drops them off.
//
//	go run ./cmd/simdriver -accept -drive
package main

import (
	"bytes"
	"encoding/json"
	"flag"
	"fmt"
	"log"
	"net/http"
	"net/url"
	"strings"
	"time"

	"github.com/gorilla/websocket"
)

var (
	api    = flag.String("api", "http://localhost:8080", "API base URL")
	phone  = flag.String("phone", "01700000001", "driver phone")
	otp    = flag.String("otp", "123456", "OTP code (DEV_OTP_CODE)")
	depart = flag.Duration("depart", 30*time.Minute, "departure time from now")
	accept = flag.Bool("accept", false, "accept every bid")
	drive  = flag.Bool("drive", false, "after accepting: start the trip, pick up and drop off the rider")
	token  string
)

// The route from the product brief.
var stops = []map[string]any{
	{"lat": 23.7104, "lng": 90.4348, "address": "Jatrabari"},
	{"lat": 23.7236, "lng": 90.3985, "address": "Chankharpul"},
	{"lat": 23.7806, "lng": 90.4163, "address": "Gulshan 1"},
}

func main() {
	flag.Parse()
	signIn()

	var created struct {
		Trip struct {
			ID uint64 `json:"id"`
		} `json:"trip"`
	}
	must(call("POST", "/api/v1/trips/", map[string]any{
		"stops": stops, "departure_at": time.Now().Add(*depart).Format(time.RFC3339), "seats": 1,
		"note": "Simulated trip",
	}, &created))
	tripID := created.Trip.ID
	log.Printf("posted trip %d: Jatrabari -> Chankharpul -> Gulshan 1, leaving in %s", tripID, *depart)

	u, _ := url.Parse(*api)
	u.Scheme = strings.Replace(u.Scheme, "http", "ws", 1)
	u.Path = "/ws"
	u.RawQuery = "token=" + url.QueryEscape(token)
	conn, _, err := websocket.DefaultDialer.Dial(u.String(), nil)
	must(err)
	defer conn.Close()

	for {
		var ev struct {
			Type string          `json:"type"`
			Data json.RawMessage `json:"data"`
		}
		if err := conn.ReadJSON(&ev); err != nil {
			log.Fatalf("websocket closed: %v", err)
		}
		log.Printf("<- %s %s", ev.Type, ev.Data)
		if ev.Type == "join.created" && *accept {
			var j struct {
				ID uint64 `json:"id"`
			}
			_ = json.Unmarshal(ev.Data, &j)
			go handle(conn, tripID, j.ID)
		}
	}
}

func handle(conn *websocket.Conn, tripID, joinID uint64) {
	time.Sleep(2 * time.Second)
	if err := call("POST", fmt.Sprintf("/api/v1/joins/%d/accept", joinID), nil, nil); err != nil {
		log.Printf("accept %d: %v", joinID, err)
		return
	}
	log.Printf("-> accepted request %d", joinID)
	if !*drive {
		return
	}
	steps := []string{
		fmt.Sprintf("/api/v1/trips/%d/start", tripID),
		fmt.Sprintf("/api/v1/joins/%d/pickup", joinID),
		fmt.Sprintf("/api/v1/joins/%d/dropoff", joinID),
		fmt.Sprintf("/api/v1/trips/%d/complete", tripID),
	}
	for i, path := range steps {
		time.Sleep(3 * time.Second)
		if i == 1 { // send a position so the rider sees the driver move
			_ = conn.WriteJSON(map[string]any{"type": "driver.location", "data": stops[1]})
		}
		if err := call("POST", path, nil, nil); err != nil {
			log.Printf("%s: %v", path, err)
			return
		}
		log.Printf("-> %s", path)
	}
}

func signIn() {
	must(call("POST", "/api/v1/auth/otp/request", map[string]string{"phone": *phone, "role": "driver"}, nil))
	var res struct {
		Registered        bool   `json:"registered"`
		Token             string `json:"token"`
		UserID            uint64 `json:"user_id"`
		RegistrationToken string `json:"registration_token"`
	}
	must(call("POST", "/api/v1/auth/otp/verify", map[string]string{"phone": *phone, "role": "driver", "code": *otp}, &res))
	if !res.Registered {
		must(call("POST", "/api/v1/auth/register", map[string]string{
			"registration_token": res.RegistrationToken, "name": "Sim Driver",
			"vehicle_type": "bike", "vehicle_model": "Honda CB Hornet", "vehicle_plate": "DHAKA METRO-HA 12-3456",
		}, &res))
		log.Printf("registered new driver")
	}
	token = res.Token
	log.Printf("signed in as driver %d", res.UserID)
}

func call(method, path string, body, out any) error {
	var buf bytes.Buffer
	if body != nil {
		_ = json.NewEncoder(&buf).Encode(body)
	}
	req, _ := http.NewRequest(method, *api+path, &buf)
	req.Header.Set("Content-Type", "application/json")
	if token != "" {
		req.Header.Set("Authorization", "Bearer "+token)
	}
	res, err := http.DefaultClient.Do(req)
	if err != nil {
		return err
	}
	defer res.Body.Close()
	if res.StatusCode >= 300 {
		var e struct{ Error string }
		_ = json.NewDecoder(res.Body).Decode(&e)
		return fmt.Errorf("%s %s: %d %s", method, path, res.StatusCode, e.Error)
	}
	if out != nil {
		return json.NewDecoder(res.Body).Decode(out)
	}
	return nil
}

func must(err error) {
	if err != nil {
		log.Fatal(err)
	}
}
