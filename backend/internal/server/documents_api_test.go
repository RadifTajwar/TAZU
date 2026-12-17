package server_test

import (
	"bytes"
	"encoding/base64"
	"encoding/json"
	"fmt"
	"io"
	"mime/multipart"
	"net/http"
	"strings"
	"testing"
	"time"
)

const testAdminPassword = "test-admin"

// Small but real file headers: the server checks what a file is, not its name.
var (
	jpegBytes = append([]byte{0xFF, 0xD8, 0xFF, 0xE0, 0x00, 0x10, 'J', 'F', 'I', 'F', 0x00}, bytes.Repeat([]byte{0x11}, 2000)...)
	pngBytes  = mustB64("iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mN8/5+hHgAHggJ/PchI7wAAAABJRU5ErkJggg==")
	pdfBytes  = []byte("%PDF-1.4\n1 0 obj << /Type /Catalog >> endobj\ntrailer << /Root 1 0 R >>\n%%EOF\n")
)

func mustB64(s string) []byte {
	b, err := base64.StdEncoding.DecodeString(s)
	if err != nil {
		panic(err)
	}
	return b
}

func inYears(n int) string { return time.Now().AddDate(n, 0, 0).Format(time.DateOnly) }

// upload sends one document as multipart/form-data.
func (u *user) upload(docType string, fields map[string]string, files map[string][]byte) resp {
	u.t.Helper()
	var buf bytes.Buffer
	mw := multipart.NewWriter(&buf)
	for k, v := range fields {
		_ = mw.WriteField(k, v)
	}
	for side, data := range files {
		fw, _ := mw.CreateFormFile(side, side+".jpg")
		_, _ = fw.Write(data)
	}
	mw.Close()
	req, _ := http.NewRequest("POST", api.URL+"/api/v1/drivers/me/documents/"+docType, &buf)
	req.Header.Set("Content-Type", mw.FormDataContentType())
	req.Header.Set("Authorization", "Bearer "+u.token)
	res, err := http.DefaultClient.Do(req)
	if err != nil {
		u.t.Fatal(err)
	}
	defer res.Body.Close()
	raw, _ := io.ReadAll(res.Body)
	out := resp{status: res.StatusCode, raw: string(raw)}
	_ = json.Unmarshal(raw, &out.body)
	return out
}

func (u *user) uploadOK(docType string, fields map[string]string, files map[string][]byte) {
	u.t.Helper()
	if r := u.upload(docType, fields, files); r.status != 200 {
		u.t.Fatalf("upload %s: %d %s", docType, r.status, r.raw)
	}
}

func (u *user) uploadFails(status int, want, docType string, fields map[string]string, files map[string][]byte) {
	u.t.Helper()
	r := u.upload(docType, fields, files)
	if r.status != status || !strings.Contains(strings.ToLower(r.raw), strings.ToLower(want)) {
		u.t.Fatalf("upload %s: want %d mentioning %q, got %d %s", docType, status, want, r.status, r.raw)
	}
}

// uploadAll uploads every document a driver of vehicle must have.
func (u *user) uploadAll(vehicle string) {
	u.t.Helper()
	photo := map[string][]byte{"photo": jpegBytes}
	twoSides := map[string][]byte{"front": jpegBytes, "back": pngBytes}
	u.uploadOK("profile_photo", nil, photo)
	u.uploadOK("nid", map[string]string{"number": "1234567890"}, twoSides)
	u.uploadOK("driving_licence", map[string]string{"number": "DK0123456L00001", "expires_on": inYears(3)}, twoSides)
	u.uploadOK("vehicle_registration", map[string]string{"number": "DHAKA METRO-HA 12-3456"}, twoSides)
	u.uploadOK("tax_token", map[string]string{"expires_on": inYears(1)}, map[string][]byte{"photo": pdfBytes})
	u.uploadOK("vehicle_photo", nil, photo)
	if vehicle == "car" {
		u.uploadOK("fitness_certificate", map[string]string{"expires_on": inYears(1)}, photo)
		u.uploadOK("insurance", map[string]string{"expires_on": inYears(1)}, photo)
	}
}

// getApproved uploads the driver's documents, submits them and has the admin approve them.
func (u *user) getApproved() {
	u.t.Helper()
	me := u.ok("GET", "/users/me", nil)
	vehicle := me["driver"].(map[string]any)["vehicle_type"].(string)
	u.uploadAll(vehicle)
	u.ok("POST", "/drivers/me/documents/submit", nil)
	admin(u.t, "POST", fmt.Sprintf("/admin/drivers/%d/approve", u.id), nil).must(u.t, 200)
}

// admin calls the admin API with the test admin password.
func admin(t *testing.T, method, path string, body any) resp {
	t.Helper()
	return adminAs(t, "admin", testAdminPassword, method, path, body, nil)
}

func adminAs(t *testing.T, name, password, method, path string, body any, header map[string]string) resp {
	t.Helper()
	var rd io.Reader
	if body != nil {
		b, _ := json.Marshal(body)
		rd = bytes.NewReader(b)
	}
	req, _ := http.NewRequest(method, api.URL+"/api/v1"+path, rd)
	req.Header.Set("Content-Type", "application/json")
	req.SetBasicAuth(name, password)
	for k, v := range header {
		req.Header.Set(k, v)
	}
	res, err := http.DefaultClient.Do(req)
	if err != nil {
		t.Fatal(err)
	}
	defer res.Body.Close()
	raw, _ := io.ReadAll(res.Body)
	out := resp{status: res.StatusCode, raw: string(raw)}
	_ = json.Unmarshal(raw, &out.body)
	return out
}

func (r resp) must(t *testing.T, status int) resp {
	t.Helper()
	if r.status != status {
		t.Fatalf("want %d, got %d %s", status, r.status, r.raw)
	}
	return r
}

func overview(u *user) map[string]any {
	u.t.Helper()
	return u.ok("GET", "/drivers/me/documents/", nil)
}

func docOf(o map[string]any, key string) map[string]any {
	for _, it := range o["documents"].([]any) {
		m := it.(map[string]any)
		if m["key"] == key {
			d, _ := m["document"].(map[string]any)
			return d
		}
	}
	return nil
}

func missing(o map[string]any) string { return fmt.Sprint(o["missing"]) }

func tripBody() map[string]any {
	return map[string]any{
		"stops":        []any{stop(jatrabari, "Jatrabari"), stop(chankharpul, "Chankharpul"), stop(gulshan1, "Gulshan 1")},
		"departure_at": time.Now().Add(time.Hour).Format(time.RFC3339),
		"seats":        1,
	}
}

func TestDriverDocumentsChecklist(t *testing.T) {
	bike := signUpWith(t, "driver", "Bike Driver", "bike", false)
	o := overview(bike)
	if o["status"] != "new" || o["can_drive"] != false {
		t.Fatalf("new driver: %v", o)
	}
	for _, want := range []string{"Your photo", "National ID card (NID)", "Driving licence", "Vehicle registration certificate", "Tax token", "Vehicle photo"} {
		if !strings.Contains(missing(o), want) {
			t.Fatalf("bike driver should need %q: %v", want, o["missing"])
		}
	}
	if strings.Contains(missing(o), "Fitness") || strings.Contains(missing(o), "Insurance") {
		t.Fatalf("a bike needs no fitness or insurance: %v", o["missing"])
	}
	if strings.Contains(missing(o), "enlistment") {
		t.Fatalf("enlistment is optional: %v", o["missing"])
	}
	me := bike.ok("GET", "/users/me", nil)
	if me["driver"].(map[string]any)["verification_status"] != "new" {
		t.Fatalf("/users/me: %v", me)
	}

	car := signUpWith(t, "driver", "Car Driver", "car", false)
	if m := missing(overview(car)); !strings.Contains(m, "Fitness certificate") || !strings.Contains(m, "Insurance certificate") {
		t.Fatalf("car driver should need fitness and insurance: %s", m)
	}

	rider := signUp(t, "rider", "Rafi Rider")
	rider.fails(403, "", "GET", "/drivers/me/documents/", nil)
}

func TestDriverCantDriveUntilApproved(t *testing.T) {
	d := signUpWith(t, "driver", "Karim Driver", "bike", false)
	d.fails(403, "upload your documents", "POST", "/trips/", tripBody())

	photo := map[string][]byte{"photo": jpegBytes}
	twoSides := map[string][]byte{"front": jpegBytes, "back": jpegBytes}

	// What a document must have.
	d.uploadFails(404, "unknown document", "passport", nil, photo)
	d.uploadFails(400, "back side", "nid", map[string]string{"number": "1234567890"}, map[string][]byte{"front": jpegBytes})
	d.uploadFails(400, "NID number is required", "nid", nil, twoSides)
	d.uploadFails(400, "NID number doesn't look right", "nid", map[string]string{"number": "12345"}, twoSides)
	d.uploadFails(400, "JPEG, PNG, WebP or PDF", "profile_photo", nil, map[string][]byte{"photo": []byte("just some text, not a picture")})
	d.uploadFails(400, "expiry date", "driving_licence", map[string]string{"number": "DK0123456L00001"}, twoSides)
	d.uploadFails(400, "expired on", "driving_licence", map[string]string{"number": "DK0123456L00001", "expires_on": inYears(-1)}, twoSides)
	d.uploadFails(400, "2027-06-30", "tax_token", map[string]string{"expires_on": "30/06/2027"}, photo)
	d.uploadFails(400, "takes these pictures", "profile_photo", nil, map[string][]byte{"photo": jpegBytes, "front": jpegBytes})
	d.uploadFails(400, "has no expiry", "vehicle_photo", map[string]string{"expires_on": inYears(1)}, photo)

	// Spaces in an NID number are fine.
	d.uploadOK("nid", map[string]string{"number": "1234 5678 90"}, twoSides)
	if n := docOf(overview(d), "nid")["number"]; n != "1234567890" {
		t.Fatalf("NID number stored as %v", n)
	}

	// Submitting needs every required document.
	d.fails(422, "add your", "POST", "/drivers/me/documents/submit", nil)
	d.uploadAll("bike")
	o := d.ok("POST", "/drivers/me/documents/submit", nil)
	if o["status"] != "in_review" || o["can_drive"] != false {
		t.Fatalf("after submit: %v", o)
	}
	d.fails(409, "already being reviewed", "POST", "/drivers/me/documents/submit", nil)
	d.fails(403, "being reviewed", "POST", "/trips/", tripBody())

	// The admin side needs the admin password, and refuses other sites' forms.
	adminAs(t, "", "", "GET", "/admin/drivers", nil, nil).must(t, 401)
	adminAs(t, "admin", "wrong", "GET", "/admin/drivers", nil, nil).must(t, 401)
	d.fails(401, "", "GET", "/admin/drivers", nil) // a driver's token is not an admin
	adminAs(t, "admin", testAdminPassword, "POST", fmt.Sprintf("/admin/drivers/%d/approve", d.id), nil,
		map[string]string{"Origin": "https://evil.example"}).must(t, 403)

	list := admin(t, "GET", "/admin/drivers?status=in_review", nil).must(t, 200)
	if !strings.Contains(list.raw, fmt.Sprintf(`"user_id":%d`, d.id)) {
		t.Fatalf("driver not in the review list: %s", list.raw)
	}

	// Reject the NID: the driver sees why and must fix it.
	admin(t, "POST", fmt.Sprintf("/admin/drivers/%d/documents/nid/reject", d.id), map[string]string{}).must(t, 400)
	admin(t, "POST", fmt.Sprintf("/admin/drivers/%d/documents/nid/reject", d.id),
		map[string]string{"reason": "The photo is blurry"}).must(t, 200)
	o = overview(d)
	if o["status"] != "rejected" || !strings.Contains(fmt.Sprint(o["review_note"]), "blurry") {
		t.Fatalf("after reject: %v", o)
	}
	if doc := docOf(o, "nid"); doc["status"] != "rejected" || doc["reject_reason"] != "The photo is blurry" {
		t.Fatalf("rejected NID: %v", doc)
	}
	admin(t, "POST", fmt.Sprintf("/admin/drivers/%d/approve", d.id), nil).must(t, 409)
	d.fails(422, "blurry", "POST", "/drivers/me/documents/submit", nil)
	d.fails(403, "not approved", "POST", "/trips/", tripBody())

	// Upload it again, submit, approve: now they can drive.
	d.uploadOK("nid", map[string]string{"number": "1234567890"}, twoSides)
	d.ok("POST", "/drivers/me/documents/submit", nil)
	admin(t, "POST", fmt.Sprintf("/admin/drivers/%d/approve", d.id), nil).must(t, 200)
	o = overview(d)
	if o["status"] != "approved" || o["can_drive"] != true {
		t.Fatalf("after approve: %v", o)
	}
	for _, key := range []string{"profile_photo", "nid", "driving_licence", "tax_token"} {
		if docOf(o, key)["status"] != "approved" {
			t.Fatalf("%s not approved: %v", key, docOf(o, key))
		}
	}
	if me := d.ok("GET", "/users/me", nil); me["driver"].(map[string]any)["verification_status"] != "approved" {
		t.Fatalf("/users/me: %v", me)
	}
	trip := id(d.ok("POST", "/trips/", tripBody()), "trip")

	// Suspended: can't start the trip already posted.
	admin(t, "POST", fmt.Sprintf("/admin/drivers/%d/reject", d.id), map[string]string{"note": "Licence reported stolen"}).must(t, 200)
	d.fails(403, "reported stolen", "POST", fmt.Sprintf("/trips/%d/start", trip), nil)
	d.fails(403, "reported stolen", "POST", "/trips/", tripBody())
}

func TestDriverDocumentFiles(t *testing.T) {
	d := signUpWith(t, "driver", "File Driver", "bike", false)
	d.uploadOK("profile_photo", nil, map[string][]byte{"photo": pngBytes})
	files := docOf(overview(d), "profile_photo")["files"].([]any)
	f := files[0].(map[string]any)
	if f["side"] != "photo" || f["content_type"] != "image/png" {
		t.Fatalf("file: %v", f)
	}
	path := fmt.Sprintf("/drivers/me/documents/files/%d", int(f["id"].(float64)))

	// The driver can open their own picture; nobody else's token can.
	r := d.do("GET", path, nil)
	if r.status != 200 || r.raw != string(pngBytes) {
		t.Fatalf("own file: %d", r.status)
	}
	other := signUpWith(t, "driver", "Other Driver", "bike", false)
	other.fails(404, "", "GET", path, nil)
	// The admin can.
	if r := admin(t, "GET", fmt.Sprintf("/admin/files/%d", int(f["id"].(float64))), nil); r.status != 200 || r.raw != string(pngBytes) {
		t.Fatalf("admin file: %d", r.status)
	}

	// Replacing a document replaces its pictures.
	d.uploadOK("profile_photo", nil, map[string][]byte{"photo": jpegBytes})
	d.fails(404, "", "GET", path, nil)
}

func TestExpiredPaperStopsDriving(t *testing.T) {
	d := signUp(t, "driver", "Expiring Driver")
	d.ok("POST", "/trips/", tripBody())

	// The tax token runs out.
	if err := testDB.Exec("UPDATE driver_documents SET expires_on = ? WHERE user_id = ? AND doc_type = 'tax_token'",
		time.Now().AddDate(0, 0, -2).Format(time.DateOnly), d.id).Error; err != nil {
		t.Fatal(err)
	}
	d.fails(403, "tax token expired", "POST", "/trips/", tripBody())
	o := overview(d)
	if o["can_drive"] != false || docOf(o, "tax_token")["expired"] != true {
		t.Fatalf("expired tax token: %v", o)
	}

	// A new tax token (waiting for review) lets them drive again.
	d.uploadOK("tax_token", map[string]string{"expires_on": inYears(1)}, map[string][]byte{"photo": jpegBytes})
	d.ok("POST", "/trips/", tripBody())
	if docOf(overview(d), "tax_token")["status"] != "pending" {
		t.Fatalf("renewed tax token should wait for review")
	}
}

func TestNewVehicleNeedsNewPapers(t *testing.T) {
	d := signUp(t, "driver", "Switching Driver")

	// Same vehicle, model name fixed: nothing changes.
	d.ok("PUT", "/users/me/vehicle", map[string]any{"vehicle_type": "bike", "vehicle_model": "Honda CB Hornet 160R", "vehicle_plate": "dhaka metro-ha 12-3456"})
	if o := overview(d); o["status"] != "approved" {
		t.Fatalf("model rename reset the driver: %v", o["status"])
	}

	// A car: its papers must be checked.
	d.ok("PUT", "/users/me/vehicle", map[string]any{"vehicle_type": "car", "vehicle_model": "Toyota Axio", "vehicle_plate": "DHAKA METRO-GA 11-2233"})
	o := overview(d)
	if o["status"] != "new" || o["can_drive"] != false {
		t.Fatalf("after vehicle change: %v", o)
	}
	if docOf(o, "vehicle_registration") != nil || docOf(o, "tax_token") != nil {
		t.Fatalf("old vehicle's papers kept: %v", o)
	}
	if docOf(o, "nid") == nil || docOf(o, "driving_licence") == nil {
		t.Fatalf("personal papers dropped: %v", o)
	}
	if m := missing(o); !strings.Contains(m, "Fitness certificate") || !strings.Contains(m, "Tax token") {
		t.Fatalf("missing for the car: %s", m)
	}
	d.fails(403, "", "POST", "/trips/", tripBody())
}

func TestAdminReviewPages(t *testing.T) {
	d := signUpWith(t, "driver", "Page Driver", "bike", false)
	d.uploadAll("bike")
	d.ok("POST", "/drivers/me/documents/submit", nil)

	page := func(method, path string, form string) (int, string, string) {
		t.Helper()
		var body io.Reader
		if form != "" {
			body = strings.NewReader(form)
		}
		req, _ := http.NewRequest(method, api.URL+path, body)
		req.SetBasicAuth("admin", testAdminPassword)
		if form != "" {
			req.Header.Set("Content-Type", "application/x-www-form-urlencoded")
		}
		res, err := http.DefaultTransport.RoundTrip(req) // don't follow redirects
		if err != nil {
			t.Fatal(err)
		}
		defer res.Body.Close()
		raw, _ := io.ReadAll(res.Body)
		return res.StatusCode, string(raw), res.Header.Get("Location")
	}

	if code, _, _ := func() (int, string, string) {
		req, _ := http.NewRequest("GET", api.URL+"/admin/", nil)
		res, _ := http.DefaultClient.Do(req)
		return res.StatusCode, "", ""
	}(); code != 401 {
		t.Fatalf("admin page without password: %d", code)
	}
	code, html, _ := page("GET", "/admin/", "")
	if code != 200 || !strings.Contains(html, "Page Driver") {
		t.Fatalf("list page: %d", code)
	}
	code, html, _ = page("GET", fmt.Sprintf("/admin/drivers/%d", d.id), "")
	if code != 200 || !strings.Contains(html, "Driving licence") || !strings.Contains(html, "DK0123456L00001") ||
		!strings.Contains(html, "/admin/files/") || !strings.Contains(html, "documents/nid/reject") {
		t.Fatalf("driver page: %d %s", code, html)
	}
	code, _, loc := page("POST", fmt.Sprintf("/admin/drivers/%d/approve", d.id), "x=1")
	if code != 303 || !strings.Contains(loc, "approved") {
		t.Fatalf("approve form: %d %s", code, loc)
	}
	if overview(d)["status"] != "approved" {
		t.Fatal("not approved by the form")
	}
}

func TestBikeIsNotAskedForFitness(t *testing.T) {
	d := signUpWith(t, "driver", "Bike Only", "bike", false)
	o := overview(d)
	for _, it := range o["documents"].([]any) {
		if it.(map[string]any)["key"] == "fitness_certificate" {
			t.Fatal("a bike driver is shown the fitness certificate")
		}
	}
	if !strings.Contains(fmt.Sprint(o["documents"]), "insurance") {
		t.Fatal("insurance should be offered (optional) to bikes")
	}
}
