package icpcertificate

import (
	"crypto/ecdsa"
	"crypto/elliptic"
	"crypto/rsa"
	"crypto/x509"
	"crypto/x509/pkix"
	"encoding/asn1"
)

// signatureAllowed reports whether R3 lists the signature algorithm. crypto/x509 gives an RSA-PSS value only when the hash
// and the MGF1 hash are the same, and no value to the other names of an algorithm.
func signatureAllowed(cert *x509.Certificate) bool {
	switch cert.SignatureAlgorithm {
	case x509.SHA256WithRSA, x509.SHA384WithRSA, x509.SHA512WithRSA,
		x509.SHA256WithRSAPSS, x509.SHA384WithRSAPSS, x509.SHA512WithRSAPSS,
		x509.ECDSAWithSHA256, x509.ECDSAWithSHA384, x509.ECDSAWithSHA512:
		return true
	default:
		return false
	}
}

var oidRSAPSS = asn1.ObjectIdentifier{1, 2, 840, 113549, 1, 1, 10}

// publicKey returns the key of the certificate, also one marked RSASSA-PSS, which crypto/x509 does not read. A CA with
// such a key still fails, because crypto/x509 cannot check what it signed.
func publicKey(cert *x509.Certificate) any {
	if cert.PublicKey != nil {
		return cert.PublicKey
	}
	var info struct {
		Algorithm pkix.AlgorithmIdentifier
		Key       asn1.BitString
	}
	if _, err := asn1.Unmarshal(cert.RawSubjectPublicKeyInfo, &info); err != nil || !info.Algorithm.Algorithm.Equal(oidRSAPSS) {
		return nil
	}
	key, err := x509.ParsePKCS1PublicKey(info.Key.Bytes)
	if err != nil {
		return nil
	}
	return key
}

// keyAllowed reports whether R3 lists the key.
func keyAllowed(cert *x509.Certificate) bool {
	switch key := publicKey(cert).(type) {
	case *rsa.PublicKey:
		bits, exponent := key.N.BitLen(), int64(key.E)
		return bits >= 2048 && bits <= 8192 && exponent >= 3 && exponent <= 4_294_967_295 && exponent%2 == 1
	case *ecdsa.PublicKey:
		return key.Curve == elliptic.P256() || key.Curve == elliptic.P384() || key.Curve == elliptic.P521()
	default:
		return false
	}
}
