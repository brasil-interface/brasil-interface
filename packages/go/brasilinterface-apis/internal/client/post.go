package client

import (
	"context"
	"io"
	"net/http"
	"strings"
)

// Post sends POST path with a JSON body and no retry (C-NET-3).
func (c *Client) Post(ctx context.Context, path, body string) (Reply, error) {
	reply, _, err := c.requestMethod(ctx, http.MethodPost, path, body)
	return reply, err
}

// requestMethod sends one HTTP request. The flag says whether another try can help.
func (c *Client) requestMethod(ctx context.Context, method, path, body string) (Reply, bool, error) {
	tryCtx, cancel := context.WithTimeout(ctx, c.timeout)
	defer cancel()
	var bodyReader io.Reader = http.NoBody
	if method == http.MethodPost {
		bodyReader = strings.NewReader(body)
	}
	req, err := http.NewRequestWithContext(tryCtx, method, c.baseURL+path, bodyReader)
	if err != nil {
		return Reply{}, false, c.noReply(tryCtx, err)
	}
	req.Header.Set("Accept", "application/json")
	req.Header.Set("User-Agent", c.userAgent)
	if method == http.MethodPost {
		req.Header.Set("Content-Type", "application/json")
	}
	resp, err := c.http.Do(req)
	if err != nil {
		return Reply{}, true, c.noReply(tryCtx, err)
	}
	defer func() { _ = resp.Body.Close() }()
	return c.reply(tryCtx, resp)
}
