package cmssign

import (
	"encoding/asn1"
	"errors"
)

const (
	maxKDFIterations      = 600_000
	maxTotalKDFIterations = 2_000_000
)

var (
	oidData           = asn1.ObjectIdentifier{1, 2, 840, 113549, 1, 7, 1}
	oidEncryptedData  = asn1.ObjectIdentifier{1, 2, 840, 113549, 1, 7, 6}
	oidPBES2          = asn1.ObjectIdentifier{1, 2, 840, 113549, 1, 5, 13}
	oidPBKDF2         = asn1.ObjectIdentifier{1, 2, 840, 113549, 1, 5, 12}
	oidPBMAC1         = asn1.ObjectIdentifier{1, 2, 840, 113549, 1, 5, 14}
	oidShroudedKeyBag = asn1.ObjectIdentifier{1, 2, 840, 113549, 1, 12, 10, 1, 2}
	oidSafeContents   = asn1.ObjectIdentifier{1, 2, 840, 113549, 1, 12, 10, 1, 6}

	errMalformed = errors.New("malformed PKCS#12")
	errLimits    = errors.New("too many iterations")
)

type algorithm struct {
	OID        asn1.ObjectIdentifier
	Parameters asn1.RawValue `asn1:"optional"`
}

type contentInfo struct {
	Type    asn1.ObjectIdentifier
	Content asn1.RawValue `asn1:"tag:0,explicit,optional"`
}

type container struct {
	Version  int
	AuthSafe contentInfo
	MacData  struct {
		Mac struct {
			Algorithm algorithm
			Digest    []byte
		}
		Salt       []byte
		Iterations int `asn1:"optional,default:1"`
	} `asn1:"optional"`
}

type encryptedData struct {
	Version int
	Info    struct {
		Type      asn1.ObjectIdentifier
		Algorithm algorithm
		Content   asn1.RawValue `asn1:"tag:0,optional"`
	}
}

type safeBag struct {
	ID         asn1.ObjectIdentifier
	Value      asn1.RawValue `asn1:"tag:0,explicit"`
	Attributes asn1.RawValue `asn1:"set,optional"`
}

type saltAndCount struct {
	Salt  asn1.RawValue
	Count int
	Rest  asn1.RawValue `asn1:"optional"`
	PRF   asn1.RawValue `asn1:"optional"`
}

// checkLimits reads what a .pfx asks for before any key is derived from its password (cmsSign.R2).
func checkLimits(pfx []byte) error {
	var file container
	if err := decode(pfx, &file); err != nil {
		return err
	}
	// PBMAC1 has a count of its own, and the libraries differ on it. With an empty password, go-pkcs12 takes no MAC.
	if mac := file.MacData.Mac.Algorithm.OID; len(mac) == 0 || mac.Equal(oidPBMAC1) {
		return errMalformed
	}
	counts := []int{max(file.MacData.Iterations, 1)}
	add := func(a algorithm) error {
		n, err := iterations(a)
		counts = append(counts, n)
		return err
	}
	var infos []contentInfo
	if err := decodeData(file.AuthSafe, &infos); err != nil {
		return err
	}
	for _, info := range infos {
		if info.Type.Equal(oidEncryptedData) {
			var encrypted encryptedData
			if err := decode(info.Content.Bytes, &encrypted); err != nil {
				return err
			}
			if err := add(encrypted.Info.Algorithm); err != nil {
				return err
			}
			continue
		}
		var bags []safeBag
		if err := decodeData(info, &bags); err != nil {
			return err
		}
		for _, bag := range bags {
			switch {
			case bag.ID.Equal(oidSafeContents):
				return errMalformed
			case bag.ID.Equal(oidShroudedKeyBag):
				var key struct {
					Algorithm algorithm
					Data      []byte
				}
				if err := decode(bag.Value.Bytes, &key); err != nil {
					return err
				}
				if err := add(key.Algorithm); err != nil {
					return err
				}
			}
		}
	}
	total := 0
	for _, n := range counts {
		if n < 1 || n > maxKDFIterations || total > maxTotalKDFIterations-n {
			return errLimits
		}
		total += n
	}
	return nil
}

func iterations(a algorithm) (int, error) {
	if a.OID.Equal(oidPBES2) {
		var parameters struct{ KDF, Scheme algorithm }
		if err := decode(a.Parameters.FullBytes, &parameters); err != nil {
			return 0, err
		}
		if !parameters.KDF.OID.Equal(oidPBKDF2) {
			return 0, errMalformed
		}
		a = parameters.KDF
	}
	var parameters saltAndCount
	err := decode(a.Parameters.FullBytes, &parameters)
	return parameters.Count, err
}

// decodeData reads the value inside the OCTET STRING of a ContentInfo of type data.
func decodeData(info contentInfo, value any) error {
	if !info.Type.Equal(oidData) {
		return errMalformed
	}
	var data []byte
	if err := decode(info.Content.Bytes, &data); err != nil {
		return err
	}
	return decode(data, value)
}

func decode(der []byte, value any) error {
	rest, err := asn1.Unmarshal(der, value)
	if err == nil && len(rest) != 0 {
		return errMalformed
	}
	return err
}
