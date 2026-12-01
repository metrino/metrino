package main

import (
	"bytes"
	"context"
	"crypto/tls"
	"crypto/x509"
	"encoding/json"
	"fmt"
	"io"
	"net/http"
	"net/http/httputil"
	"net/url"
	"os"
	"strconv"
	"strings"
)

// trinoUser is the Trino account the proxy signs in as (password.db). Trino runs each query as the user in
// X-Trino-User, which newHandler sets.
const trinoUser = "metabase"

// statementURIs are the fields of Trino's query results that point back at Trino: the client polls nextUri for
// the next page, and may follow the other two.
// https://trino.io/docs/current/develop/client-protocol.html
var statementURIs = []string{"nextUri", "infoUri", "partialCancelUri"}

// proxyBaseKey holds, in the outgoing request's context, the proxy's own base URL as its client reached it.
type proxyBaseKey struct{}

// newTrinoProxy returns the reverse proxy to Trino, which signs every request in as trinoUser.
//
// Trino requires HTTPS for passwords, but the client (Metabase) talks plain HTTP to the proxy, which is fine
// because it's on the same pod's loopback. Trino builds the URIs in its responses from the address it was reached
// at, the https:// one the proxy connected to, so the proxy points them back at itself. Otherwise the client
// would poll Trino directly, over HTTPS with a certificate it doesn't trust.
func newTrinoProxy(trino *url.URL, password string, transport http.RoundTripper) *httputil.ReverseProxy {
	return &httputil.ReverseProxy{
		Transport: transport,
		Rewrite: func(r *httputil.ProxyRequest) {
			r.SetURL(trino)
			r.Out.SetBasicAuth(trinoUser, password)
			// Only the proxy says who a query runs as (X-Trino-User).
			r.Out.Header.Del("X-Trino-Original-User")
			// Without it, Go's transport asks for gzip itself and decompresses the response, so
			// rewriteStatementURIs can read it.
			r.Out.Header.Del("Accept-Encoding")
			base := "http://" + r.In.Host
			r.Out = r.Out.WithContext(context.WithValue(r.Out.Context(), proxyBaseKey{}, base))
		},
		ModifyResponse: func(resp *http.Response) error {
			base, _ := resp.Request.Context().Value(proxyBaseKey{}).(string)
			return rewriteStatementURIs(resp, base)
		},
	}
}

// trinoTransport returns the transport to Trino, trusting only the certificates in caFile (PEM), such as
// Trino's own self-signed one. With no caFile, it trusts the system's CAs.
func trinoTransport(caFile string) (http.RoundTripper, error) {
	if caFile == "" {
		return http.DefaultTransport, nil
	}
	pem, err := os.ReadFile(caFile)
	if err != nil {
		return nil, err
	}
	pool := x509.NewCertPool()
	if !pool.AppendCertsFromPEM(pem) {
		return nil, fmt.Errorf("no certificates in %s", caFile)
	}
	transport := http.DefaultTransport.(*http.Transport).Clone()
	transport.TLSClientConfig = &tls.Config{RootCAs: pool}
	return transport, nil
}

// rewriteStatementURIs points the URIs in a query-results response (/v1/statement) at base.
func rewriteStatementURIs(resp *http.Response, base string) error {
	if !strings.HasPrefix(resp.Request.URL.Path, "/v1/statement") ||
		!strings.HasPrefix(resp.Header.Get("Content-Type"), "application/json") {
		return nil
	}
	body, err := io.ReadAll(resp.Body)
	resp.Body.Close()
	if err != nil {
		return err
	}
	body, err = rewriteResults(body, base)
	if err != nil {
		return err
	}
	resp.Body = io.NopCloser(bytes.NewReader(body))
	resp.ContentLength = int64(len(body))
	resp.Header.Set("Content-Length", strconv.Itoa(len(body)))
	return nil
}

// rewriteResults returns Trino's query results with the scheme and host of each of statementURIs replaced by
// base's. Everything else, such as the rows in "data", is copied as it is, not parsed.
func rewriteResults(body []byte, base string) ([]byte, error) {
	baseURL, err := url.Parse(base)
	if err != nil {
		return nil, err
	}
	var results map[string]json.RawMessage
	if err := json.Unmarshal(body, &results); err != nil {
		return nil, fmt.Errorf("reading Trino's query results: %w", err)
	}
	changed := false
	for _, field := range statementURIs {
		raw, ok := results[field]
		if !ok {
			continue
		}
		var uri string
		if err := json.Unmarshal(raw, &uri); err != nil {
			return nil, fmt.Errorf("reading %s: %w", field, err)
		}
		parsed, err := url.Parse(uri)
		if err != nil {
			return nil, fmt.Errorf("reading %s: %w", field, err)
		}
		parsed.Scheme, parsed.Host = baseURL.Scheme, baseURL.Host
		results[field], _ = json.Marshal(parsed.String())
		changed = true
	}
	if !changed {
		return body, nil
	}
	var out bytes.Buffer
	encoder := json.NewEncoder(&out)
	encoder.SetEscapeHTML(false) // Leave <, > and & in the rows as Trino sent them.
	if err := encoder.Encode(results); err != nil {
		return nil, err
	}
	return out.Bytes(), nil
}
