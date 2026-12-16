.PHONY: run build test vet tidy migrate-new

run:
	go run ./cmd/api

build:
	go build -o bin/api ./cmd/api

test:
	go test ./...

vet:
	go vet ./...

tidy:
	go mod tidy

# Usage: make migrate-new name=add_ratings
migrate-new:
	@n=$$(ls migrations/*.up.sql 2>/dev/null | wc -l); \
	v=$$(printf "%06d" $$((n + 1))); \
	touch migrations/$${v}_$(name).up.sql migrations/$${v}_$(name).down.sql; \
	echo "created migrations/$${v}_$(name).{up,down}.sql"
