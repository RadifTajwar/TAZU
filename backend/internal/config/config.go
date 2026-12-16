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

	MatchRadiusKm   float64
	MatchMaxDrivers int

	Currency string

	FCMCredentialsFile string
	FCMProjectID       string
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

		MatchRadiusKm:   getFloat("MATCH_RADIUS_KM", 3),
		MatchMaxDrivers: getInt("MATCH_MAX_DRIVERS", 5),

		Currency: get("CURRENCY", "BDT"),

		FCMCredentialsFile: get("FCM_CREDENTIALS_FILE", ""),
		FCMProjectID:       get("FCM_PROJECT_ID", ""),
	}
}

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
