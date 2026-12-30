package eval

import (
	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface-apis/siconfi"
)

const (
	siconfiAnnexKey       = "annex"
	siconfiStatementKey   = "statementType"
	siconfiPeriodicityKey = "periodicity"
	notStringMsg          = "option is not a string"
)

func strOpt[T any](key string, v any, wrap func(string) T) (T, error) {
	var zero T
	s, ok := v.(string)
	if !ok {
		return zero, invalidArgError{field: key, rule: optionRule, message: notStringMsg}
	}
	return wrap(s), nil
}

func mapOpts[T any](
	o map[string]any,
	builders map[string]func(string) T,
	fallback func(string, any) (T, error),
) ([]T, error) {
	var opts []T
	for key, v := range o {
		if v == nil {
			continue
		}
		var (
			opt T
			err error
		)
		if build, ok := builders[key]; ok {
			opt, err = strOpt(key, v, build)
		} else {
			opt, err = fallback(key, v)
		}
		if err != nil {
			return nil, err
		}
		opts = append(opts, opt)
	}
	return opts, nil
}

var (
	rreoBuilders = map[string]func(string) siconfi.GetRreoOption{
		siconfiStatementKey: func(s string) siconfi.GetRreoOption {
			return siconfi.GetRreoWithStatementType(siconfi.StatementType(s))
		},
		siconfiAnnexKey: siconfi.GetRreoWithAnnex,
	}
	rgfBuilders = map[string]func(string) siconfi.GetRgfOption{
		siconfiPeriodicityKey: func(s string) siconfi.GetRgfOption {
			return siconfi.GetRgfWithPeriodicity(siconfi.Periodicity(s))
		},
		siconfiStatementKey: func(s string) siconfi.GetRgfOption {
			return siconfi.GetRgfWithStatementType(siconfi.StatementType(s))
		},
		siconfiAnnexKey: siconfi.GetRgfWithAnnex,
	}
	dcaBuilders = map[string]func(string) siconfi.GetDcaOption{
		siconfiAnnexKey: siconfi.GetDcaWithAnnex,
	}
)

func getRreoOpts(o map[string]any) ([]siconfi.GetRreoOption, error) {
	return mapOpts(o, rreoBuilders, func(k string, v any) (siconfi.GetRreoOption, error) { return clientOpt(k, v) })
}

func getRgfOpts(o map[string]any) ([]siconfi.GetRgfOption, error) {
	return mapOpts(o, rgfBuilders, func(k string, v any) (siconfi.GetRgfOption, error) { return clientOpt(k, v) })
}

func getDcaOpts(o map[string]any) ([]siconfi.GetDcaOption, error) {
	return mapOpts(o, dcaBuilders, func(k string, v any) (siconfi.GetDcaOption, error) { return clientOpt(k, v) })
}
