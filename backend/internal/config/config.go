// Package config loads runtime configuration from environment variables.
package config

import (
	"os"
	"strconv"
	"time"

	"github.com/joho/godotenv"
)

type Config struct {
	Env      string
	HTTPAddr string

	MySQLDSN       string
	MigrateOnStart bool

	RedisAddr     string
	RedisPassword string
	RedisDB       int

	JWTSecret string
	JWTTTL    time.Duration

	// DevOTPCode, when set, is accepted for every phone number. Never set it in production.
	DevOTPCode string
	OTPTTL     time.Duration

	// FarePerKm is the suggested price per km of the rider's segment, in whole currency units (22 BDT).
	FarePerKm int64
	// RouteMaxDetourKm is how far a rider's pickup or dropoff may be from the driver's route:
	// 0.5 km each side makes the 1 km wide corridor riders can tap in.
	RouteMaxDetourKm float64
	// AvgSpeedKmh estimates travel time when no road provider gives one.
	AvgSpeedKmh float64

	// Road routing: "google", "osrm", "straight", or empty to pick from the keys below.
	RoutingProvider    string
	GoogleRoutesAPIKey string
	OSRMURL            string

	// Place names for map taps (reverse geocoding). "off" turns them off.
	NominatimURL    string
	GeocodeLanguage string

	Currency string

	FCMCredentialsFile string
	FCMProjectID       string

	// UploadDir keeps driver document pictures.
	UploadDir string
	// AdminUser and AdminPassword guard /admin (driver document review). An empty
	// password switches the admin side off; in development it defaults to "tazu-admin".
	AdminUser     string
	AdminPassword string
	// RequireDriverDocuments makes drivers upload papers and wait for approval before they
	// can post or start trips. Off by default for now: drivers drive right after sign-up.
	RequireDriverDocuments bool
}

// Load reads a .env file if present, then the process environment.
func Load() Config {
	_ = godotenv.Load()

	return Config{
		Env:      get("APP_ENV", "development"),
		HTTPAddr: get("HTTP_ADDR", ":8080"),

		MySQLDSN:       get("MYSQL_DSN", "tazu:tazu@tcp(localhost:3306)/tazu?parseTime=true&multiStatements=true"),
		MigrateOnStart: getBool("MIGRATE_ON_START", true),

		RedisAddr:     get("REDIS_ADDR", "localhost:6379"),
		RedisPassword: get("REDIS_PASSWORD", ""),
		RedisDB:       getInt("REDIS_DB", 0),

		JWTSecret: get("JWT_SECRET", "change-me"),
		JWTTTL:    getDuration("JWT_TTL", 30*24*time.Hour),

		DevOTPCode: get("DEV_OTP_CODE", ""),
		OTPTTL:     getDuration("OTP_TTL", 5*time.Minute),

		FarePerKm:        int64(getInt("FARE_PER_KM", 22)),
		RouteMaxDetourKm: getFloat("ROUTE_MAX_DETOUR_KM", 0.5),
		AvgSpeedKmh:      getFloat("AVG_SPEED_KMH", 20),

		RoutingProvider:    get("ROUTING_PROVIDER", ""),
		GoogleRoutesAPIKey: get("GOOGLE_ROUTES_API_KEY", ""),
		OSRMURL:            get("OSRM_URL", PublicOSRM),
		NominatimURL:       get("NOMINATIM_URL", "https://nominatim.openstreetmap.org"),
		GeocodeLanguage:    get("GEOCODE_LANGUAGE", "en"),

		Currency: get("CURRENCY", "BDT"),

		FCMCredentialsFile: get("FCM_CREDENTIALS_FILE", ""),
		FCMProjectID:       get("FCM_PROJECT_ID", ""),

		UploadDir:     get("UPLOAD_DIR", "./data/uploads"),
		AdminUser:     get("ADMIN_USER", "admin"),
		AdminPassword: adminPassword(),

		RequireDriverDocuments: getBool("REQUIRE_DRIVER_DOCUMENTS", false),
	}
}

func adminPassword() string {
	if v := get("ADMIN_PASSWORD", ""); v != "" {
		return v
	}
	if get("APP_ENV", "development") == "development" {
		return DevAdminPassword
	}
	return ""
}

// DevAdminPassword is the /admin password in development when ADMIN_PASSWORD is not set.
const DevAdminPassword = "tazu-admin"

func (c Config) IsDev() bool { return c.Env == "development" }

func get(key, def string) string {
	if v, ok := os.LookupEnv(key); ok && v != "" {
		return v
	}
	return def
}

func getInt(key string, def int) int {
	if v, err := strconv.Atoi(os.Getenv(key)); err == nil {
		return v
	}
	return def
}

func getFloat(key string, def float64) float64 {
	if v, err := strconv.ParseFloat(os.Getenv(key), 64); err == nil {
		return v
	}
	return def
}

func getBool(key string, def bool) bool {
	if v, err := strconv.ParseBool(os.Getenv(key)); err == nil {
		return v
	}
	return def
}

func getDuration(key string, def time.Duration) time.Duration {
	if v, err := time.ParseDuration(os.Getenv(key)); err == nil {
		return v
	}
	return def
}

// PublicOSRM is the free OSRM demo server (OpenStreetMap data, car profile).
// Fine for development; its usage policy allows light use only, so run your
// own OSRM (scripts/osrm-bangladesh.sh) before real traffic.
const PublicOSRM = "https://router.project-osrm.org"
