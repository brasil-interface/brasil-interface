package client

import (
	"context"
	"net/http"
	"strings"
)

// Post sends POST path with a JSON body and no retry (C-NET-3).
func (c *Client) Post(ctx context.Context, path, body string) (Reply, error) {
	reply, err := c.Send(ctx, &Request{Path: path, JSON: body, MaxBody: maxBody})
	if err != nil {
		return Reply{}, err
	}
	if err := c.refused(reply); err != nil {
		return Reply{}, err
	}
	return reply, nil
}

// newRequest is the HTTP request of r: a GET, or a POST of its JSON or its form.
func (c *Client) newRequest(ctx context.Context, r *Request) (*http.Request, error) {
	method, body, contentType := http.MethodGet, "", ""
	switch {
	case r.JSON != "":
		method, body, contentType = http.MethodPost, r.JSON, "application/json"
	case r.Form != nil:
		method, body, contentType = http.MethodPost, r.Form.Encode(), "application/x-www-form-urlencoded"
	default: // a GET
	}
	req, err := http.NewRequestWithContext(ctx, method, c.baseURL+r.Path, strings.NewReader(body))
	if err != nil {
		return nil, c.noReply(ctx, err)
	}
	req.Header.Set("Accept", "application/json")
	req.Header.Set("User-Agent", c.userAgent)
	if contentType != "" {
		req.Header.Set("Content-Type", contentType)
	}
	if r.Form != nil {
		req.SetBasicAuth(r.User, r.Password)
	}
	return req, nil
}
