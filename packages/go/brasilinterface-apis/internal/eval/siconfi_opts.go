package eval

import (
	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface-apis/siconfi"
)

const (
	siconfiAnnexKey       = "annex"
	siconfiStatementKey   = "statementType"
	siconfiPeriodicityKey = "periodicity"
)

func strOpt(key string, v any) (string, error) {
	s, ok := v.(string)
	if !ok {
		return "", invalidArgError{field: key, rule: optionRule, message: "option is not a string"}
	}
	return s, nil
}

func getRreoOpts(o map[string]any) ([]siconfi.GetRreoOption, error) {
	var opts []siconfi.GetRreoOption
	for key, v := range o {
		if v == nil {
			continue
		}
		switch key {
		case siconfiStatementKey:
			s, err := strOpt(key, v)
			if err != nil {
				return nil, err
			}
			opts = append(opts, siconfi.GetRreoWithStatementType(siconfi.StatementType(s)))
		case siconfiAnnexKey:
			s, err := strOpt(key, v)
			if err != nil {
				return nil, err
			}
			opts = append(opts, siconfi.GetRreoWithAnnex(s))
		default:
			opt, err := clientOpt(key, v)
			if err != nil {
				return nil, err
			}
			opts = append(opts, opt)
		}
	}
	return opts, nil
}

func getRgfOpts(o map[string]any) ([]siconfi.GetRgfOption, error) {
	var opts []siconfi.GetRgfOption
	for key, v := range o {
		if v == nil {
			continue
		}
		switch key {
		case siconfiPeriodicityKey:
			s, err := strOpt(key, v)
			if err != nil {
				return nil, err
			}
			opts = append(opts, siconfi.GetRgfWithPeriodicity(siconfi.Periodicity(s)))
		case siconfiStatementKey:
			s, err := strOpt(key, v)
			if err != nil {
				return nil, err
			}
			opts = append(opts, siconfi.GetRgfWithStatementType(siconfi.StatementType(s)))
		case siconfiAnnexKey:
			s, err := strOpt(key, v)
			if err != nil {
				return nil, err
			}
			opts = append(opts, siconfi.GetRgfWithAnnex(s))
		default:
			opt, err := clientOpt(key, v)
			if err != nil {
				return nil, err
			}
			opts = append(opts, opt)
		}
	}
	return opts, nil
}

func getDcaOpts(o map[string]any) ([]siconfi.GetDcaOption, error) {
	var opts []siconfi.GetDcaOption
	for key, v := range o {
		if v == nil {
			continue
		}
		if key == siconfiAnnexKey {
			s, err := strOpt(key, v)
			if err != nil {
				return nil, err
			}
			opts = append(opts, siconfi.GetDcaWithAnnex(s))
			continue
		}
		opt, err := clientOpt(key, v)
		if err != nil {
			return nil, err
		}
		opts = append(opts, opt)
	}
	return opts, nil
}
