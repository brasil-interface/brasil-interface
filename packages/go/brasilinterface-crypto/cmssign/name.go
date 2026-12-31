package cmssign

import (
	"encoding/asn1"
	"encoding/hex"
	"errors"
	"slices"
	"strings"
	"unicode/utf8"
)

// attributeNames is the RFC 4514 section 3 table. Any other attribute is written as its dotted OID.
var attributeNames = map[string]string{
	"2.5.4.3":                    "CN",
	"2.5.4.6":                    "C",
	"2.5.4.7":                    "L",
	"2.5.4.8":                    "ST",
	"2.5.4.9":                    "STREET",
	"2.5.4.10":                   "O",
	"2.5.4.11":                   "OU",
	"0.9.2342.19200300.100.1.1":  "UID",
	"0.9.2342.19200300.100.1.25": "DC",
}

type attribute struct {
	Type  asn1.ObjectIdentifier
	Value asn1.RawValue
}

// attributeSET is one RDN; encoding/asn1 reads a slice type as a SET when its name ends in SET.
type attributeSET []attribute

// formatName formats a DER subject as cmsSign.R5 says.
func formatName(der []byte) (string, error) {
	var rdns []attributeSET
	rest, err := asn1.Unmarshal(der, &rdns)
	if err != nil {
		return "", err
	}
	if len(rest) != 0 {
		return "", errors.New("trailing data after name")
	}
	slices.Reverse(rdns)
	parts := make([]string, 0, len(rdns))
	for _, rdn := range rdns {
		attrs := make([]string, 0, len(rdn))
		for _, a := range rdn {
			attrs = append(attrs, formatAttribute(a))
		}
		parts = append(parts, strings.Join(attrs, "+"))
	}
	return strings.Join(parts, ","), nil
}

func formatAttribute(a attribute) string {
	oid := a.Type.String()
	name, known := attributeNames[oid]
	if !known {
		name = oid
	}
	tag := a.Value.Tag
	ascii := !slices.ContainsFunc(a.Value.Bytes, func(b byte) bool { return b > 127 })
	text := a.Value.Class == asn1.ClassUniversal && !a.Value.IsCompound &&
		(tag == asn1.TagUTF8String && utf8.Valid(a.Value.Bytes) ||
			(tag == asn1.TagPrintableString || tag == asn1.TagIA5String) && ascii)
	if known && text {
		return name + "=" + escapeValue(string(a.Value.Bytes))
	}
	return name + "=#" + hex.EncodeToString(a.Value.FullBytes)
}

// escapeValue escapes an attribute value per RFC 4514 section 2.4.
func escapeValue(value string) string {
	var out strings.Builder
	for i, ch := range value {
		switch {
		case ch == 0:
			out.WriteString(`\00`)
			continue
		case strings.ContainsRune(`\,+"<>;`, ch),
			i == 0 && (ch == ' ' || ch == '#'),
			i == len(value)-1 && ch == ' ':
			out.WriteByte('\\')
		}
		out.WriteRune(ch)
	}
	return out.String()
}
