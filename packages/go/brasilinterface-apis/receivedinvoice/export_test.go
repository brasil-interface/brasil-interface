package receivedinvoice

import (
	"context"
	"crypto/tls"
)

// Prepared is the address and the TLS of the request ListSince would send. It sends nothing.
func Prepared(ctx context.Context, request *ListSinceRequest, opts ...Option) (string, *tls.Config, error) {
	ready, err := prepare(ctx, listQuery(request), opts)
	if err != nil {
		return "", nil, err
	}
	return ready.baseURL + servicePath, ready.tls, nil
}
