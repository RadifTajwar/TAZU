package driverdocs

import "testing"

func TestCatalog(t *testing.T) {
	seen := map[string]bool{}
	for _, d := range Catalog {
		if seen[d.Key] {
			t.Fatalf("duplicate %s", d.Key)
		}
		seen[d.Key] = true
		if len(d.Sides) == 0 {
			t.Fatalf("%s has no pictures", d.Key)
		}
	}
	req := func(key, vehicle string) bool { d, _ := Lookup(key); return d.Required(vehicle) }
	for _, v := range []string{"bike", "car"} {
		for _, k := range []string{"profile_photo", "nid", "driving_licence", "vehicle_registration", "tax_token", "vehicle_photo"} {
			if !req(k, v) {
				t.Errorf("%s should be required for a %s", k, v)
			}
		}
	}
	if req("fitness_certificate", "bike") || !req("fitness_certificate", "car") || !req("insurance", "car") {
		t.Error("fitness and insurance: cars only")
	}
	fit, _ := Lookup("fitness_certificate")
	ins, _ := Lookup("insurance")
	if fit.Applies("bike") || !fit.Applies("car") || !ins.Applies("bike") {
		t.Error("a bike is not asked for a fitness certificate; insurance is optional for it")
	}
	if req("brta_enlistment", "bike") || req("brta_enlistment", "car") {
		t.Error("enlistment is optional")
	}
}

func TestNumbers(t *testing.T) {
	nid, _ := Lookup("nid")
	for n, ok := range map[string]bool{"1234567890": true, "1234567890123": true, "12345678901234567": true, "12345": false, "12345678901": false} {
		if nid.NumberValid(nid.Normalize(n)) != ok {
			t.Errorf("NID %s: want %v", n, ok)
		}
	}
	if nid.Normalize(" 1234 567 890 ") != "1234567890" {
		t.Error("NID spaces")
	}
	reg, _ := Lookup("vehicle_registration")
	if got := reg.Normalize(" dhaka  metro-ha 12-3456"); got != "DHAKA METRO-HA 12-3456" || !reg.NumberValid(got) {
		t.Errorf("plate %q", got)
	}
	photo, _ := Lookup("profile_photo")
	if !photo.NumberValid("") || photo.NumberValid("x") {
		t.Error("a photo has no number")
	}
	if lowerFirst("Driving licence") != "driving licence" || lowerFirst("NID") != "NID" {
		t.Error("lowerFirst")
	}
}
