package main

import (
	"compress/gzip"
	"encoding/json"
	"encoding/pem"
	"io"
	"net/http"
	"net/http/httptest"
	"net/url"
	"os"
	"path/filepath"
	"strconv"
	"strings"
	"testing"
)

func TestRewriteResults(t *testing.T) {
	body := `{"id":"q1","infoUri":"https://trino:8443/ui/query.html?q1",` +
		`"partialCancelUri":"https://trino:8443/v1/statement/executing/partialCancel/q1/0/s/1",` +
		`"nextUri":"https://trino:8443/v1/statement/executing/q1/s/1",` +
		`"data":[["https://trino:8443/v1/statement/executing/q1/s/1","<a & b>",1.50]]}`
	got, err := rewriteResults([]byte(body), "http://localhost:9090")
	if err != nil {
		t.Fatal(err)
	}
	var results map[string]json.RawMessage
	if err := json.Unmarshal(got, &results); err != nil {
		t.Fatalf("not JSON: %v\n%s", err, got)
	}
	for field, want := range map[string]string{
		"nextUri":          `"http://localhost:9090/v1/statement/executing/q1/s/1"`,
		"infoUri":          `"http://localhost:9090/ui/query.html?q1"`,
		"partialCancelUri": `"http://localhost:9090/v1/statement/executing/partialCancel/q1/0/s/1"`,
		"id":               `"q1"`,
		// The rows, even one that looks like Trino's URI, are untouched (1.50 isn't reparsed to 1.5).
		"data": `[["https://trino:8443/v1/statement/executing/q1/s/1","<a & b>",1.50]]`,
	} {
		if got := string(results[field]); got != want {
			t.Errorf("%s: got %s, want %s", field, got, want)
		}
	}
}

func TestRewriteResultsWithoutURIs(t *testing.T) {
	// The last page of a query has no nextUri, and the body is left as it is.
	body := `{"id": "q1", "stats": {"state": "FINISHED"}}`
	got, err := rewriteResults([]byte(body), "http://localhost:9090")
	if err != nil || string(got) != body {
		t.Errorf("got %q, %v; want the body unchanged", got, err)
	}
}

// TestTrinoProxy runs the proxy against a fake Trino served over HTTPS with its own certificate, which, like
// Trino, gzips its responses when asked and builds nextUri from the address it was reached at.
func TestTrinoProxy(t *testing.T) {
	var gotUser, gotPassword, gotOriginalUser string
	trino := httptest.NewTLSServer(http.HandlerFunc(func(rw http.ResponseWriter, req *http.Request) {
		gotUser, gotPassword, _ = req.BasicAuth()
		gotOriginalUser = req.Header.Get("X-Trino-Original-User")
		results := `{"id":"q1","nextUri":"https://` + req.Host + `/v1/statement/queued/q1/s/1","data":[[1]]}`
		rw.Header().Set("Content-Type", "application/json")
		if !strings.Contains(req.Header.Get("Accept-Encoding"), "gzip") {
			rw.Write([]byte(results))
			return
		}
		rw.Header().Set("Content-Encoding", "gzip")
		gz := gzip.NewWriter(rw)
		gz.Write([]byte(results))
		gz.Close()
	}))
	defer trino.Close()

	// Trust only the fake Trino's certificate, as the proxy trusts only Trino's.
	caFile := filepath.Join(t.TempDir(), "trino.crt")
	cert := pem.EncodeToMemory(&pem.Block{Type: "CERTIFICATE", Bytes: trino.Certificate().Raw})
	if err := os.WriteFile(caFile, cert, 0o644); err != nil {
		t.Fatal(err)
	}
	transport, err := trinoTransport(caFile)
	if err != nil {
		t.Fatal(err)
	}
	trinoURL, _ := url.Parse(trino.URL)
	proxy := newTrinoProxy(trinoURL, "secret", transport)

	// As Metabase sends it: to the proxy's address, accepting gzip.
	req := httptest.NewRequest("POST", "http://localhost:9090/v1/statement", strings.NewReader("SELECT 1"))
	req.Header.Set("Accept-Encoding", "gzip")
	req.Header.Set("X-Trino-Original-User", "admin")
	rec := httptest.NewRecorder()
	proxy.ServeHTTP(rec, req)

	if rec.Code != http.StatusOK {
		t.Fatalf("got status %d: %s", rec.Code, rec.Body)
	}
	if gotUser != trinoUser || gotPassword != "secret" {
		t.Errorf("Trino got basic auth %q:%q, want %q:%q", gotUser, gotPassword, trinoUser, "secret")
	}
	if gotOriginalUser != "" {
		t.Errorf("Trino got X-Trino-Original-User %q, want none", gotOriginalUser)
	}
	body, _ := io.ReadAll(rec.Body)
	var results struct {
		NextURI string `json:"nextUri"`
	}
	if err := json.Unmarshal(body, &results); err != nil {
		t.Fatalf("response isn't plain JSON: %v\n%q", err, body)
	}
	if want := "http://localhost:9090/v1/statement/queued/q1/s/1"; results.NextURI != want {
		t.Errorf("nextUri: got %q, want %q", results.NextURI, want)
	}
	if got := rec.Header().Get("Content-Length"); got != strconv.Itoa(len(body)) {
		t.Errorf("Content-Length is %s, but the body is %d bytes", got, len(body))
	}
}

func TestTrinoProxyUntrustedCertificate(t *testing.T) {
	trino := httptest.NewTLSServer(http.HandlerFunc(func(rw http.ResponseWriter, req *http.Request) {
		t.Error("the proxy sent the password to a server it shouldn't trust")
	}))
	defer trino.Close()
	trinoURL, _ := url.Parse(trino.URL)
	// The system's CAs, which didn't sign the fake Trino's certificate.
	proxy := newTrinoProxy(trinoURL, "secret", http.DefaultTransport)

	rec := httptest.NewRecorder()
	proxy.ServeHTTP(rec, httptest.NewRequest("POST", "http://localhost:9090/v1/statement", strings.NewReader("SELECT 1")))
	if rec.Code != http.StatusBadGateway {
		t.Errorf("got status %d, want %d", rec.Code, http.StatusBadGateway)
	}
}
