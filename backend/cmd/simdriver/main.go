// Command simdriver is a dev tool that plays a driver against a running API:
// it logs in with the dev OTP, goes online, streams location over WebSocket,
// and (with -accept) accepts, starts and completes the first ride offered.
//
//	go run ./cmd/simdriver -phone 01700000001 -lat 23.7808 -lng 90.4067 -accept
package main

import (
	"bytes"
	"encoding/json"
	"flag"
	"fmt"
	"log"
	"math/rand/v2"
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
	lat    = flag.Float64("lat", 23.7808, "start latitude")
	lng    = flag.Float64("lng", 90.4067, "start longitude")
	accept = flag.Bool("accept", false, "accept, start and complete the first offered ride")
	token  string
)

func main() {
	flag.Parse()
	must(call("POST", "/api/v1/auth/otp/request", map[string]string{"phone": *phone, "role": "driver"}, nil))
	var login struct {
		Token  string `json:"token"`
		UserID uint64 `json:"user_id"`
	}
	must(call("POST", "/api/v1/auth/otp/verify", map[string]string{"phone": *phone, "role": "driver", "code": *otp}, &login))
	token = login.Token
	log.Printf("logged in as driver %d", login.UserID)
	must(call("POST", "/api/v1/drivers/me/online", map[string]float64{"lat": *lat, "lng": *lng}, nil))
	log.Printf("online at %.5f,%.5f", *lat, *lng)

	u, _ := url.Parse(*api)
	u.Scheme = strings.Replace(u.Scheme, "http", "ws", 1)
	u.Path = "/ws"
	u.RawQuery = "token=" + url.QueryEscape(token)
	conn, _, err := websocket.DefaultDialer.Dial(u.String(), nil)
	must(err)
	defer conn.Close()

	go func() {
		for range time.Tick(3 * time.Second) {
			*lat += (rand.Float64() - 0.5) * 0.0005
			*lng += (rand.Float64() - 0.5) * 0.0005
			data, _ := json.Marshal(map[string]float64{"lat": *lat, "lng": *lng, "heading": rand.Float64() * 360})
			if err := conn.WriteJSON(map[string]any{"type": "driver.location", "data": json.RawMessage(data)}); err != nil {
				return
			}
		}
	}()

	for {
		var ev struct {
			Type string          `json:"type"`
			Data json.RawMessage `json:"data"`
		}
		if err := conn.ReadJSON(&ev); err != nil {
			log.Fatalf("websocket closed: %v", err)
		}
		log.Printf("<- %s %s", ev.Type, ev.Data)
		if ev.Type == "ride.offer" && *accept {
			var offer struct {
				Ride struct {
					ID uint64 `json:"id"`
				} `json:"ride"`
			}
			_ = json.Unmarshal(ev.Data, &offer)
			go drive(offer.Ride.ID)
			*accept = false
		}
	}
}

func drive(id uint64) {
	for _, step := range []string{"accept", "start", "complete"} {
		time.Sleep(2 * time.Second)
		if err := call("POST", fmt.Sprintf("/api/v1/rides/%d/%s", id, step), nil, nil); err != nil {
			log.Printf("%s ride %d: %v", step, id, err)
			return
		}
		log.Printf("-> %s ride %d", step, id)
	}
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
