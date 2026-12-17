FROM golang:1.26-alpine AS build
WORKDIR /src
COPY go.mod go.sum ./
RUN go mod download
COPY . .
RUN CGO_ENABLED=0 go build -trimpath -ldflags="-s -w" -o /out/api ./cmd/api && mkdir -p /out/uploads

FROM gcr.io/distroless/static-debian12:nonroot
COPY --from=build /out/api /api
# Driver document pictures (UPLOAD_DIR); a volume is mounted here in docker-compose.
COPY --from=build --chown=nonroot:nonroot /out/uploads /data/uploads
EXPOSE 8080
ENTRYPOINT ["/api"]
