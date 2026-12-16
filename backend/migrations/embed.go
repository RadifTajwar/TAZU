// Package migrations embeds the SQL migrations so the binary can apply them on start.
// Add new files as NNNNNN_name.up.sql / NNNNNN_name.down.sql.
package migrations

import "embed"

//go:embed *.sql
var FS embed.FS
