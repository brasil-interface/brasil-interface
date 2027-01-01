package main

import (
	"fmt"
	"log"
	"os"

	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface-crypto/icpcertificate"
)

func main() {
	certificate, err := os.ReadFile("certificate.pem")
	if err != nil {
		log.Fatal(err)
	}
	intermediate, err := os.ReadFile("intermediate.pem")
	if err != nil {
		log.Fatal(err)
	}
	info, err := icpcertificate.Inspect(string(certificate), &icpcertificate.Options{
		IntermediatesPem: []string{string(intermediate)},
		Purpose:          icpcertificate.PurposeSigning,
	})
	if err != nil {
		log.Fatal(err)
	}
	fmt.Println(info.Kind, info.Status, info.FailureReason)
}
