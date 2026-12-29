<?php

declare(strict_types=1);

namespace BrasilInterface;

use BrasilInterface\Internal\PixBody;
use BrasilInterface\Internal\PixFields;

/**
 * Received Pix: the JSON body of a refund, and the notices the PSP sends to your webhook (pixPayment.R1 to R8). The library receives
 * and sends nothing: the server and the HTTP client are yours.
 */
final class PixPayment
{
    /**
     * The JSON body that asks for a refund, for `PUT /pix/{e2eid}/devolucao/{id}` of the Pix API (pixPayment.R1). It sends nothing.
     *
     * @throws BrasilInterfaceException invalid_argument for the first field that is wrong
     */
    public static function buildRefund(RefundInput $fields): string
    {
        $fn = 'pixPayment.buildRefund';
        PixFields::utf8($fn, 'pixPayment.R1', ['amount' => $fields->amount, 'nature' => $fields->nature, 'description' => $fields->description]);
        $body = '{"valor":' . PixFields::money(PixFields::hundredths($fn, 'amount', 'pixPayment.R2', $fields->amount));
        if ($fields->nature !== null) {
            $nature = PixFields::choice($fn, 'nature', 'pixPayment.R3', ['ORIGINAL', 'RETIRADA'], $fields->nature);
            $body .= ',"natureza":"' . $nature . '"';
        }
        if ($fields->description !== null) {
            $body .= ',"descricao":' . PixFields::text($fn, 'description', 'pixPayment.R4', 140, $fields->description);
        }

        return $body . '}';
    }

    /**
     * The payments of a notification, in order (pixPayment.R6). A notification does not prove the payment: confirm the sender or ask
     * the PSP.
     *
     * @return list<PixPaymentInfo>
     *
     * @throws BrasilInterfaceException invalid_input for a body that is not the JSON of a Pix notification
     */
    public static function getPayments(string $body): array
    {
        $read = new PixBody('pixPayment.getPayments', 'pixPayment.R5');
        $items = $read->list($read->parse($body), 'pix', 'pixPayment.R6') ?? throw $read->bad('pix', 'pixPayment.R6');

        return \array_map(static fn(\stdClass $pix): PixPaymentInfo => new PixPaymentInfo(
            endToEndId: $read->text($pix, 'endToEndId'),
            amount: $read->amount($pix, 'valor'),
            paidAt: $read->text($pix, 'horario'),
            txid: $read->optional($pix, 'txid'),
            receiver: $read->optional($pix, 'chave'),
            message: $read->optional($pix, 'infoPagador'),
        ), $items);
    }

    /**
     * The refunds of every payment of a notification, in order (pixPayment.R7). The errors are those of {@see getPayments}.
     *
     * @return list<PixRefundInfo>
     */
    public static function getRefunds(string $body): array
    {
        $read = new PixBody('pixPayment.getRefunds', 'pixPayment.R5');
        $items = $read->list($read->parse($body), 'pix', 'pixPayment.R7') ?? throw $read->bad('pix', 'pixPayment.R7');
        $refunds = [];
        foreach ($items as $pix) {
            $endToEndId = $read->text($pix, 'endToEndId');
            foreach ($read->list($pix, 'devolucoes') ?? [] as $refund) {
                $times = $read->object($refund->horario ?? null, 'horario');
                $refunds[] = new PixRefundInfo(
                    endToEndId: $endToEndId,
                    refundId: $read->text($refund, 'id'),
                    returnId: $read->text($refund, 'rtrId'),
                    amount: $read->amount($refund, 'valor'),
                    status: $read->text($refund, 'status'),
                    nature: $read->optional($refund, 'natureza') ?? 'ORIGINAL',
                    requestedAt: $read->optional($times, 'solicitacao'),
                    settledAt: $read->optional($times, 'liquidacao'),
                    reason: $read->optional($refund, 'motivo'),
                );
            }
        }

        return $refunds;
    }

    /**
     * The charges of a charge notification: the immediate ones, then the ones with a due date (pixPayment.R8). The errors are those
     * of {@see getPayments}.
     *
     * @return list<PixChargeNotice>
     */
    public static function getCharges(string $body): array
    {
        $read = new PixBody('pixPayment.getCharges', 'pixPayment.R5');
        $node = $read->parse($body);
        $immediate = $read->list($node, 'cobs', 'pixPayment.R8');
        $due = $read->list($node, 'cobsv', 'pixPayment.R8');
        if ($immediate === null && $due === null) {
            throw $read->bad('cobs', 'pixPayment.R8');
        }

        $charges = [];
        foreach (['immediate' => $immediate ?? [], 'due' => $due ?? []] as $type => $list) {
            foreach ($list as $charge) {
                $charges[] = new PixChargeNotice(
                    type: $type,
                    txid: $read->text($charge, 'txid'),
                    status: $read->text($charge, 'status'),
                    amount: $read->optionalAmount($read->child($charge, 'valor'), 'original'),
                    pixCode: $read->optional($charge, 'pixCopiaECola'),
                );
            }
        }

        return $charges;
    }
}
