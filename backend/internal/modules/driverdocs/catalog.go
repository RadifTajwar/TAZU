// Package driverdocs holds the papers a driver must upload before they can drive,
// and the review that approves them.
//
// What is asked follows what Uber and Pathao ask of drivers in Bangladesh
// (driving licence, NID, vehicle registration, tax token, fitness and insurance
// for cars, a profile photo) plus the BRTA ride-sharing enlistment certificate
// that the Ride-sharing Service Guidelines 2017 call for.
//
// Flow: new -> (all required documents uploaded, driver submits) -> in_review ->
// approved, or rejected with a reason per document. A rejected driver re-uploads
// the rejected documents and submits again. Only approved drivers can post or
// start trips, and only while none of their required papers has expired.
package driverdocs

import (
	"regexp"
	"strings"
)

// Verification states of a driver (driver_profiles.verification_status).
const (
	StatusNew      = "new"       // documents missing, or not yet submitted
	StatusInReview = "in_review" // submitted, waiting for an admin
	StatusApproved = "approved"  // may drive
	StatusRejected = "rejected"  // an admin rejected one or more documents
)

// Document states.
const (
	DocPending  = "pending"
	DocApproved = "approved"
	DocRejected = "rejected"
)

// Sides of a document. Photos (profile, vehicle) have one picture.
const (
	SideFront = "front"
	SideBack  = "back"
	SidePhoto = "photo"
)

// DocType describes one paper the driver uploads.
type DocType struct {
	Key   string `json:"key"`
	Title string `json:"title"`
	Hint  string `json:"hint"`
	// Sides are the pictures to upload: [photo], or [front, back].
	Sides []string `json:"sides"`
	// NumberLabel names the document's number field; empty when there is none.
	NumberLabel string `json:"number_label,omitempty"`
	NumberHint  string `json:"number_hint,omitempty"`
	HasExpiry   bool   `json:"has_expiry"`
	// RequiredFor lists the vehicle types that must have it; others may add it.
	RequiredFor []string `json:"required_for"`
	// OnlyFor, when set, hides it from other vehicle types (a bike has no fitness certificate).
	OnlyFor []string `json:"only_for,omitempty"`
	// Vehicle documents are dropped when the driver changes their vehicle.
	Vehicle bool `json:"vehicle"`

	number *regexp.Regexp
}

// Required reports whether a driver of vehicleType must upload it.
func (d DocType) Required(vehicleType string) bool {
	for _, v := range d.RequiredFor {
		if v == vehicleType {
			return true
		}
	}
	return false
}

// Applies reports whether a driver of vehicleType is asked for it at all.
func (d DocType) Applies(vehicleType string) bool {
	if len(d.OnlyFor) == 0 {
		return true
	}
	for _, v := range d.OnlyFor {
		if v == vehicleType {
			return true
		}
	}
	return false
}

// NumberValid reports whether n looks like this document's number.
func (d DocType) NumberValid(n string) bool {
	if d.NumberLabel == "" {
		return n == ""
	}
	return d.number == nil || d.number.MatchString(n)
}

var both = []string{"bike", "car"}
var carOnly = []string{"car"}

// Catalog is every document, in the order the app shows them.
var Catalog = []DocType{
	{
		Key: "profile_photo", Title: "Your photo",
		Hint:  "A clear photo of your face, looking at the camera, no sunglasses or cap. Riders see it.",
		Sides: []string{SidePhoto}, RequiredFor: both,
	},
	{
		Key: "nid", Title: "National ID card (NID)",
		Hint:        "Both sides of your NID or smart card.",
		Sides:       []string{SideFront, SideBack},
		NumberLabel: "NID number", NumberHint: "10, 13 or 17 digits",
		RequiredFor: both,
		number:      regexp.MustCompile(`^([0-9]{10}|[0-9]{13}|[0-9]{17})$`),
	},
	{
		Key: "driving_licence", Title: "Driving licence",
		Hint:        "Both sides of your BRTA driving licence. It must be valid for your vehicle.",
		Sides:       []string{SideFront, SideBack},
		NumberLabel: "Licence number", NumberHint: "e.g. DK0123456L00001",
		HasExpiry: true, RequiredFor: both,
		number: regexp.MustCompile(`^[A-Z0-9/-]{5,25}$`),
	},
	{
		Key: "vehicle_registration", Title: "Vehicle registration certificate",
		Hint:        "BRTA registration (blue book or smart card) of the vehicle you drive, both sides.",
		Sides:       []string{SideFront, SideBack},
		NumberLabel: "Registration number", NumberHint: "As on the number plate, e.g. DHAKA METRO-HA 12-3456",
		RequiredFor: both, Vehicle: true,
		number: regexp.MustCompile(`^[A-Z0-9 .-]{4,30}$`),
	},
	{
		Key: "tax_token", Title: "Tax token",
		Hint:  "The current tax token of the vehicle.",
		Sides: []string{SidePhoto}, HasExpiry: true, RequiredFor: both, Vehicle: true,
	},
	{
		Key: "fitness_certificate", Title: "Fitness certificate",
		Hint:  "BRTA fitness certificate of the car. Motorcycles don't need one.",
		Sides: []string{SidePhoto}, HasExpiry: true, RequiredFor: carOnly, OnlyFor: carOnly, Vehicle: true,
	},
	{
		Key: "insurance", Title: "Insurance certificate",
		Hint:  "Insurance of the vehicle (at least third-party). Required for cars.",
		Sides: []string{SidePhoto}, HasExpiry: true, RequiredFor: carOnly, Vehicle: true,
	},
	{
		Key: "vehicle_photo", Title: "Vehicle photo",
		Hint:  "The vehicle from the front, with the number plate readable.",
		Sides: []string{SidePhoto}, RequiredFor: both, Vehicle: true,
	},
	{
		Key: "brta_enlistment", Title: "BRTA ride-sharing enlistment",
		Hint:  "Optional for now: the BRTA ride-sharing enlistment certificate, if you have one.",
		Sides: []string{SidePhoto}, HasExpiry: true, Vehicle: true,
	},
}

// Lookup returns the document type with key.
func Lookup(key string) (DocType, bool) {
	for _, d := range Catalog {
		if d.Key == key {
			return d, true
		}
	}
	return DocType{}, false
}

// Normalize upper-cases a document number and squeezes its spaces. NID and
// licence numbers lose their spaces altogether ("1234 567 890" -> "1234567890").
func (d DocType) Normalize(n string) string {
	n = strings.Join(strings.Fields(strings.ToUpper(n)), " ")
	if d.Key == "nid" || d.Key == "driving_licence" {
		n = strings.ReplaceAll(n, " ", "")
	}
	return n
}
