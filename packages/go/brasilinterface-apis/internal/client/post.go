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

// newRequest is the HTTP request of r: a GET, or a POST of its JSON, its XML or its form.
func (c *Client) newRequest(ctx context.Context, r *Request) (*http.Request, error) {
	method, body, contentType, accept := http.MethodGet, "", "", "application/json"
	switch {
	case r.JSON != "":
		method, body, contentType = http.MethodPost, r.JSON, "application/json"
	case r.XML != "":
		method, body, contentType, accept = http.MethodPost, r.XML, "text/xml; charset=utf-8", "text/xml"
	case r.Form != nil:
		method, body, contentType = http.MethodPost, r.Form.Encode(), "application/x-www-form-urlencoded"
	default: // a GET
	}
	req, err := http.NewRequestWithContext(ctx, method, c.baseURL+r.Path, strings.NewReader(body))
	if err != nil {
		return nil, c.noReply(ctx, err)
	}
	req.Header.Set("Accept", accept)
	req.Header.Set("User-Agent", c.userAgent)
	if contentType != "" {
		req.Header.Set("Content-Type", contentType)
	}
	if r.SOAPAction != "" {
		req.Header.Set("SOAPAction", `"`+r.SOAPAction+`"`)
	}
	if r.Form != nil {
		req.SetBasicAuth(r.User, r.Password)
	}
	return req, nil
}
