package routing

import (
	"math"
	"strings"

	"tazu/backend/internal/platform/geo"
)

// Encode writes points in Google's encoded polyline format (precision 5),
// which Google Routes and OSRM both return and the apps decode.
func Encode(points []geo.Point) string {
	var b strings.Builder
	var lastLat, lastLng int64
	for _, p := range points {
		lat, lng := int64(math.Round(p.Lat*1e5)), int64(math.Round(p.Lng*1e5))
		encodeValue(&b, lat-lastLat)
		encodeValue(&b, lng-lastLng)
		lastLat, lastLng = lat, lng
	}
	return b.String()
}

func encodeValue(b *strings.Builder, v int64) {
	v <<= 1
	if v < 0 {
		v = ^v
	}
	for v >= 0x20 {
		b.WriteByte(byte((0x20 | (v & 0x1f)) + 63))
		v >>= 5
	}
	b.WriteByte(byte(v + 63))
}

// Decode reads an encoded polyline. Malformed input yields the points read so far.
func Decode(s string) []geo.Point {
	var out []geo.Point
	var lat, lng int64
	for i := 0; i < len(s); {
		dLat, n, ok := decodeValue(s, i)
		if !ok {
			break
		}
		dLng, m, ok := decodeValue(s, n)
		if !ok {
			break
		}
		i = m
		lat += dLat
		lng += dLng
		out = append(out, geo.Point{Lat: float64(lat) / 1e5, Lng: float64(lng) / 1e5})
	}
	return out
}

func decodeValue(s string, i int) (int64, int, bool) {
	var result int64
	var shift uint
	for i < len(s) {
		c := int64(s[i]) - 63
		i++
		result |= (c & 0x1f) << shift
		shift += 5
		if c < 0x20 {
			if result&1 != 0 {
				return ^(result >> 1), i, true
			}
			return result >> 1, i, true
		}
	}
	return 0, i, false
}
