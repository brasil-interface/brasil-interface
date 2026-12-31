package eval_test

import (
	"errors"
	"testing"

	apis "github.com/brasil-interface/brasil-interface/packages/go/brasilinterface-apis"
	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface-apis/camara"
	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface-apis/ipeadata"
	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface-apis/senado"
)

// The eval program refuses a zero timeout itself, so the shared cases do not reach the check of the clients.
func TestClientsRefuseAZeroTimeoutBeforeTheArguments(t *testing.T) {
	t.Parallel()
	ctx, zero := t.Context(), apis.WithTimeout(0)
	_, deputies := camara.ListDeputies(ctx, "", zero)
	_, bills := camara.ListBills(ctx, "", 0, 0, zero)
	_, metadata := ipeadata.GetMetadata(ctx, "", zero)
	_, senators := senado.ListSenators(ctx, zero)
	_, senator := senado.GetSenator(ctx, 0, zero)
	for fn, err := range map[string]error{
		listDeputies:           deputies,
		"camara.listBills":     bills,
		"ipeadata.getMetadata": metadata,
		"senado.listSenators":  senators,
		"senado.getSenator":    senator,
	} {
		var refused *apis.Error
		if !errors.As(err, &refused) || refused.Rule != "C-NET-2" {
			t.Errorf("%s with a zero timeout = %v; want rule C-NET-2", fn, err)
		}
	}
}
