package pixautomatic

import "github.com/brasil-interface/brasil-interface/packages/go/brasilinterface/internal/pixbody"

// RecurrenceNotice is a recurrence that changed.
type RecurrenceNotice struct {
	// RecurrenceId is the recurrence id.
	RecurrenceId string `json:"recurrenceId"`
	// Status is CRIADA, APROVADA, REJEITADA, EXPIRADA, CANCELADA, or a status the API adds later.
	Status string `json:"status"`
	// ReasonCode is the code of the rejection or cancellation, if any.
	ReasonCode *string `json:"reasonCode"`
	// Reason is the text of the rejection or cancellation, if any.
	Reason *string `json:"reason"`
}

// RecurringChargeNotice is a recurring charge that changed.
type RecurringChargeNotice struct {
	RecurrenceNotice
	// Txid is the txid of the charge.
	Txid string `json:"txid"`
	// Amount is the amount in reais, such as "100.00", if the charge has one.
	Amount *string `json:"amount"`
}

// notice reads the fields both notices have (pixAutomatic.R14). The reason is the rejection when it is there and not
// empty, else the cancellation.
func notice(read *pixbody.Reader, node pixbody.Node) RecurrenceNotice {
	end := read.Child(node, "encerramento")
	why := read.Child(end, "rejeicao")
	if len(why) == 0 {
		why = read.Child(end, "cancelamento")
	}
	return RecurrenceNotice{
		RecurrenceId: read.Text(node, "idRec"),
		Status:       read.Text(node, "status"),
		ReasonCode:   read.Optional(why, "codigo"),
		Reason:       read.Optional(why, "descricao"),
	}
}
