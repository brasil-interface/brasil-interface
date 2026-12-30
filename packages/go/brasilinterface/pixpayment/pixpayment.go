// Package pixpayment reads what the PSP sends when a Pix arrives, when a refund ends or when a charge changes, and
// builds the body that asks for a refund (pixPayment.R1 to R8). It sends nothing: a notification does not prove the
// payment, so confirm the sender or ask the PSP.
package pixpayment

import (
	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface/internal/pixbody"
	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface/internal/pixfields"
)

// RefundInput holds the fields of a refund. Optional fields are nil when not given.
type RefundInput struct {
	// Amount is the amount in reais to give back, such as "7.89" (pixPayment.R2).
	Amount string
	// Nature is ORIGINAL or RETIRADA (pixPayment.R3). Without it, the PSP takes ORIGINAL.
	Nature *string
	// Description is the text shown to the payer, 1 to 140 characters (pixPayment.R4).
	Description *string
}

// Info is a received Pix.
type Info struct {
	// EndToEndId is the end-to-end id, unique for each Pix.
	EndToEndId string `json:"endToEndId"`
	// Amount is the amount in reais, such as "110.00".
	Amount string `json:"amount"`
	// PaidAt is when it was paid, as the PSP writes it.
	PaidAt string `json:"paidAt"`
	// Txid is the txid of the charge it pays, if any.
	Txid *string `json:"txid"`
	// Receiver is the Pix key that received.
	Receiver *string `json:"receiver"`
	// Message is the text the payer wrote.
	Message *string `json:"message"`
}

// PixRefundInfo is a refund of a received Pix.
type PixRefundInfo struct {
	// EndToEndId is the end-to-end id of the Pix.
	EndToEndId string `json:"endToEndId"`
	// RefundId is the id the receiver gave the refund.
	RefundId string `json:"refundId"`
	// ReturnId is the id of the refund in the Pix system (rtrId).
	ReturnId string `json:"returnId"`
	Amount   string `json:"amount"`
	// Status is EM_PROCESSAMENTO, DEVOLVIDO, NAO_REALIZADO, or a status the API adds later.
	Status string `json:"status"`
	Nature string `json:"nature"`
	// RequestedAt is when the refund was asked for, if the PSP says.
	RequestedAt *string `json:"requestedAt"`
	// SettledAt is when the refund was settled, if it was.
	SettledAt *string `json:"settledAt"`
	// Reason is why it was refused, if it was.
	Reason *string `json:"reason"`
}

// PixChargeNotice is a charge that changed.
type PixChargeNotice struct {
	// Type is immediate or due.
	Type string `json:"type"`
	Txid string `json:"txid"`
	// Status is ATIVA, CONCLUIDA and others, as the PSP writes it.
	Status string `json:"status"`
	// Amount is the amount in reais, such as "37.00", if the charge has one.
	Amount *string `json:"amount"`
	// PixCode is the Pix code to copy and paste.
	PixCode *string `json:"pixCode"`
}

// BuildRefund is the JSON body that asks for a refund, for PUT /pix/{e2eid}/devolucao/{id} of the Pix API
// (pixPayment.R1). It sends nothing. The error is invalid_argument for the first field that is wrong.
func BuildRefund(in RefundInput) (string, error) {
	r := pixfields.New("pixPayment.buildRefund", "pixPayment.R1", "")
	body := `{"valor":` + pixfields.Money(r.Positive("amount", "pixPayment.R2", in.Amount))
	if in.Nature != nil {
		nature := r.Choice("nature", "pixPayment.R3", []string{"ORIGINAL", "RETIRADA"}, *in.Nature)
		body += `,"natureza":"` + nature + `"`
	}
	if in.Description != nil {
		body += `,"descricao":` + r.Text("description", "pixPayment.R4", 140, *in.Description)
	}
	if err := r.Err(); err != nil {
		return "", err
	}
	return body + "}", nil
}

// GetPayments is the payments of a notification, in order (pixPayment.R6). A notification does not prove the payment.
// The error is invalid_input for a body that is not the JSON of a Pix notification.
func GetPayments(body string) ([]Info, error) {
	read := pixbody.New("pixPayment.getPayments", "pixPayment.R5")
	items, found := read.List(read.Parse(body), "pix", "pixPayment.R6")
	if !found {
		read.Bad("pix", "pixPayment.R6")
	}
	out := make([]Info, 0, len(items))
	for _, pix := range items {
		out = append(out, Info{
			EndToEndId: read.Text(pix, "endToEndId"),
			Amount:     read.Amount(pix, "valor"),
			PaidAt:     read.Text(pix, "horario"),
			Txid:       read.Optional(pix, "txid"),
			Receiver:   read.Optional(pix, "chave"),
			Message:    read.Optional(pix, "infoPagador"),
		})
	}
	if err := read.Err(); err != nil {
		return nil, err
	}
	return out, nil
}

// GetRefunds is the refunds of every payment of a notification, in order (pixPayment.R7). The errors are those of
// GetPayments.
func GetRefunds(body string) ([]PixRefundInfo, error) {
	read := pixbody.New("pixPayment.getRefunds", "pixPayment.R5")
	items, found := read.List(read.Parse(body), "pix", "pixPayment.R7")
	if !found {
		read.Bad("pix", "pixPayment.R7")
	}
	out := []PixRefundInfo{}
	for _, pix := range items {
		endToEndId := read.Text(pix, "endToEndId")
		refunds, _ := read.List(pix, "devolucoes", "pixPayment.R5")
		for _, refund := range refunds {
			times := read.Object(refund["horario"], "horario")
			out = append(out, PixRefundInfo{
				EndToEndId:  endToEndId,
				RefundId:    read.Text(refund, "id"),
				ReturnId:    read.Text(refund, "rtrId"),
				Amount:      read.Amount(refund, "valor"),
				Status:      read.Text(refund, "status"),
				Nature:      orDefault(read.Optional(refund, "natureza"), "ORIGINAL"),
				RequestedAt: read.Optional(times, "solicitacao"),
				SettledAt:   read.Optional(times, "liquidacao"),
				Reason:      read.Optional(refund, "motivo"),
			})
		}
	}
	if err := read.Err(); err != nil {
		return nil, err
	}
	return out, nil
}

// GetCharges is the charges of a charge notification: the immediate ones, then the ones with a due date
// (pixPayment.R8). The errors are those of GetPayments.
func GetCharges(body string) ([]PixChargeNotice, error) {
	read := pixbody.New("pixPayment.getCharges", "pixPayment.R5")
	node := read.Parse(body)
	immediate, hasImmediate := read.List(node, "cobs", "pixPayment.R8")
	due, hasDue := read.List(node, "cobsv", "pixPayment.R8")
	if !hasImmediate && !hasDue {
		read.Bad("cobs", "pixPayment.R8")
	}
	out := []PixChargeNotice{}
	for _, group := range []struct {
		typ     string
		charges []pixbody.Node
	}{{"immediate", immediate}, {"due", due}} {
		for _, charge := range group.charges {
			out = append(out, PixChargeNotice{
				Type:    group.typ,
				Txid:    read.Text(charge, "txid"),
				Status:  read.Text(charge, "status"),
				Amount:  read.OptionalAmount(read.Child(charge, "valor"), "original"),
				PixCode: read.Optional(charge, "pixCopiaECola"),
			})
		}
	}
	if err := read.Err(); err != nil {
		return nil, err
	}
	return out, nil
}

// orDefault is the text of s, or def when s is nil.
func orDefault(s *string, def string) string {
	if s == nil {
		return def
	}
	return *s
}
