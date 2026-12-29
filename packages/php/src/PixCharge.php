<?php

declare(strict_types=1);

namespace BrasilInterface;

use BrasilInterface\Internal\Holidays;
use BrasilInterface\Internal\Isodate;
use BrasilInterface\Internal\Normalise;
use BrasilInterface\Internal\PixFields;

/**
 * The JSON body of a Pix charge, for the Pix API (pixCharge.R1 to R19). The text is built here, with no JSON library, and nothing is sent.
 *
 * Text arguments are `string`: under `strict_types`, a value that is not a string raises `\TypeError` before the function runs (C-NORM-1).
 */
final class PixCharge
{
    private const TXID = '/\A[0-9A-Za-z]{26,35}\z/'; // R1
    private const SECONDS = '/\A[0-9]{1,10}\z/'; // R8
    private const DAYS = '/\A[0-9]{1,4}\z/'; // R11
    private const MAX_SECONDS = 2147483647; // R8
    private const DEFAULT_SECONDS = 86400; // R8: one day
    private const DEFAULT_DAYS = 30; // R11
    private const HUNDRED = 10000; // 100 percent, in hundredths

    /**
     * Whether the value can be the txid of a charge: 26 to 35 letters and digits, with the ends trimmed (pixCharge.R1).
     */
    public static function isValidTxid(string $value): bool
    {
        return \preg_match(self::TXID, Normalise::bounded($value) ?? '') === 1;
    }

    /**
     * The JSON body of an immediate charge, for `PUT /cob/{txid}` or `POST /cob` of the Pix API (pixCharge.R3). It sends nothing.
     *
     * @throws BrasilInterfaceException invalid_argument for the first field that is wrong
     */
    public static function buildImmediate(ImmediateChargeInput $fields): string
    {
        $fn = 'pixCharge.buildImmediate';
        PixFields::utf8($fn, 'pixCharge.R3', [
            'receiver' => $fields->receiver,
            'amount' => $fields->amount,
            'payerTaxId' => $fields->payerTaxId,
            'payerName' => $fields->payerName,
            'expiration' => $fields->expiration,
            'message' => $fields->message,
        ]);
        $receiver = self::receiver($fn, $fields->receiver);
        $amount = PixFields::hundredths($fn, 'amount', 'pixCharge.R5', $fields->amount);
        $payer = self::payer($fn, $fields->payerTaxId, $fields->payerName);
        $seconds = self::whole($fn, 'expiration', 'pixCharge.R8', self::SECONDS, $fields->expiration, self::DEFAULT_SECONDS);
        if ($seconds < 1 || $seconds > self::MAX_SECONDS) {
            throw PixFields::bad($fn, 'expiration', 'pixCharge.R8');
        }
        $message = self::message($fn, $fields->message);

        return '{"calendario":{"expiracao":' . $seconds . '}' . $payer
            . ',"valor":{"original":' . PixFields::money($amount) . '}' . self::closing($receiver, $message);
    }

    /**
     * The JSON body of a charge with a due date, for `PUT /cobv/{txid}` of the Pix API (pixCharge.R3). It sends nothing and has no
     * clock: the PSP refuses a due date in the past. The errors are those of {@see buildImmediate}.
     *
     * @throws BrasilInterfaceException invalid_argument for the first field that is wrong
     */
    public static function buildDue(DueChargeInput $fields): string
    {
        $fn = 'pixCharge.buildDue';
        PixFields::utf8($fn, 'pixCharge.R3', [
            'receiver' => $fields->receiver,
            'amount' => $fields->amount,
            'dueDate' => $fields->dueDate,
            'payerTaxId' => $fields->payerTaxId,
            'payerName' => $fields->payerName,
            'validityDays' => $fields->validityDays,
            'fineType' => $fields->fineType,
            'fineValue' => $fields->fineValue,
            'interestType' => $fields->interestType,
            'interestValue' => $fields->interestValue,
            'rebateType' => $fields->rebateType,
            'rebateValue' => $fields->rebateValue,
            'discountType' => $fields->discountType,
            'discountValue' => $fields->discountValue,
            'discountDate' => $fields->discountDate,
            'message' => $fields->message,
        ]);
        $receiver = self::receiver($fn, $fields->receiver);
        $amount = PixFields::hundredths($fn, 'amount', 'pixCharge.R5', $fields->amount);
        $due = Isodate::parseDay($fields->dueDate) ?? throw PixFields::bad($fn, 'dueDate', 'pixCharge.R10');
        $payer = self::payer($fn, $fields->payerTaxId, $fields->payerName);
        $days = self::whole($fn, 'validityDays', 'pixCharge.R11', self::DAYS, $fields->validityDays, self::DEFAULT_DAYS);
        $fine = self::pair($fn, 'fine', 'pixCharge.R12', '12', $fields->fineType, $fields->fineValue);
        $interest = self::pair($fn, 'interest', 'pixCharge.R13', '12345678', $fields->interestType, $fields->interestValue);
        $rebate = self::pair($fn, 'rebate', 'pixCharge.R14', '12', $fields->rebateType, $fields->rebateValue);
        if ($rebate !== null && $rebate[1] >= ($rebate[0] === '1' ? $amount : self::HUNDRED)) {
            throw PixFields::bad($fn, 'rebateValue', 'pixCharge.R14');
        }
        $discount = self::pair($fn, 'discount', 'pixCharge.R15', '123456', $fields->discountType, $fields->discountValue);
        if ($discount !== null && $discount[1] >= (\str_contains('134', $discount[0]) ? $amount : self::HUNDRED)) {
            throw PixFields::bad($fn, 'discountValue', 'pixCharge.R15');
        }
        $fixed = $discount !== null && \str_contains('12', $discount[0]);
        $last = Isodate::parseDay($fields->discountDate);
        if ($fixed ? ($last === null || $last > $due) : $fields->discountDate !== null) {
            throw PixFields::bad($fn, 'discountDate', 'pixCharge.R15');
        }
        $message = self::message($fn, $fields->message);

        $values = '"original":' . PixFields::money($amount);
        if ($fine !== null) {
            $values .= ',"multa":' . self::charge($fine);
        }
        if ($interest !== null) {
            $values .= ',"juros":' . self::charge($interest);
        }
        if ($rebate !== null) {
            $values .= ',"abatimento":' . self::charge($rebate);
        }
        if ($discount !== null) {
            $percent = '"valorPerc":' . PixFields::money($discount[1]);
            $how = $fixed ? '"descontoDataFixa":[{"data":"' . $fields->discountDate . '",' . $percent . '}]' : $percent;
            $values .= ',"desconto":{"modalidade":' . $discount[0] . ',' . $how . '}';
        }

        return '{"calendario":{"dataDeVencimento":"' . $fields->dueDate . '","validadeAposVencimento":' . $days . '}' . $payer
            . ',"valor":{' . $values . '}' . self::closing($receiver, $message);
    }

    /**
     * The last day a charge with a due date can be paid (pixCharge.R16). A due date that is not a business day moves to the next
     * one, `$validityDays` calendar days are counted from it, and the last day moves the same way. `$closedDays` lists the holidays
     * of the payer's city, which the library does not know: pass `[]` for none. `$uf` adds that state's holidays (pixCharge.R17).
     *
     * @throws BrasilInterfaceException invalid_input for a bad due date (R18), invalid_argument for bad `$validityDays`, `$closedDays`
     *                                  or `$uf`, unsupported for a UF whose holidays are on hold, out_of_range past 9999-12-31 (R19)
     */
    public static function getLastPaymentDate(string $dueDate, mixed $validityDays, mixed $closedDays, ?string $uf = null): string
    {
        $fn = 'pixCharge.getLastPaymentDate';
        $business = Holidays::businessDays(Holidays::rowsFor($fn, $uf, 'pixCharge.R17'));
        if (!\is_int($validityDays) || $validityDays < 0) {
            throw BrasilInterfaceException::badArgument($fn, 'validityDays', 'pixCharge.R18', 'validityDays must be 0 or more');
        }
        $parsed = \is_array($closedDays) && \array_is_list($closedDays) ? \array_map(Isodate::parseDay(...), $closedDays) : [null];
        if (\in_array(null, $parsed, true)) {
            throw BrasilInterfaceException::badArgument($fn, 'closedDays', 'pixCharge.R17', 'closedDays must be a list of dates');
        }
        $due = Isodate::parseDay($dueDate)
            ?? throw new BrasilInterfaceException(ErrorKind::InvalidInput, $fn, "{$fn}: the due date is not a real day", rule: 'pixCharge.R18');
        $closed = \array_fill_keys($parsed, true);

        $start = self::open($due, $business, $closed);
        // A count past the last day is cut to the first day after it, which is out of range: the sum cannot overflow.
        $last = self::open($start + \min($validityDays, Isodate::fromCivil(9999, 12, 31) - $start + 1), $business, $closed);
        if (!Isodate::inRange($last)) {
            throw new BrasilInterfaceException(ErrorKind::OutOfRange, $fn, "{$fn}: the last day is after 9999-12-31", rule: 'pixCharge.R19');
        }

        return Isodate::toIso($last);
    }

    /** The Pix key that receives, trimmed, as a JSON string (pixCharge.R4). */
    private static function receiver(string $fn, string $receiver): string
    {
        if (!PixKey::isValid($receiver)) {
            throw PixFields::bad($fn, 'receiver', 'pixCharge.R4');
        }

        return PixFields::quote(Normalise::trimmed($receiver));
    }

    /**
     * The `devedor` member, with its comma, or '' when an immediate charge has neither the document nor the name (pixCharge.R6, R7).
     */
    private static function payer(string $fn, ?string $taxId, ?string $name): string
    {
        $document = $taxId === null ? null : PixFields::document($fn, $taxId, 'pixCharge.R6');
        if ($document === null && $name === null) {
            return '';
        }
        if ($document === null || $name === null) {
            throw PixFields::bad($fn, 'payerName', 'pixCharge.R7');
        }

        return ',"devedor":{' . $document . ',"nome":' . PixFields::text($fn, 'payerName', 'pixCharge.R7', 200, $name, 'pixCharge.R2') . '}';
    }

    /** A whole number from its text, or `$standard` when the field is absent (pixCharge.R8, R11). */
    private static function whole(string $fn, string $field, string $rule, string $shape, ?string $text, int $standard): int
    {
        if ($text === null) {
            return $standard;
        }
        if (\preg_match($shape, $text) !== 1) {
            throw PixFields::bad($fn, $field, $rule);
        }

        return (int) $text;
    }

    /**
     * The type and the value in hundredths of a fine, interest, rebate or discount, or null when both are absent. Each comes with
     * the other (pixCharge.R12 to R15).
     *
     * @return array{string, int}|null
     */
    private static function pair(string $fn, string $name, string $rule, string $types, ?string $type, ?string $value): ?array
    {
        if ($type !== null && (\strlen($type) !== 1 || !\str_contains($types, $type))) {
            throw PixFields::bad($fn, "{$name}Type", $rule);
        }
        if ($type === null && $value === null) {
            return null;
        }
        if ($type === null || $value === null) {
            throw PixFields::bad($fn, "{$name}Value", $rule);
        }

        return [$type, PixFields::hundredths($fn, "{$name}Value", $rule, $value)];
    }

    /** The text shown to the payer, or null when absent (pixCharge.R9). */
    private static function message(string $fn, ?string $text): ?string
    {
        return $text === null ? null : PixFields::text($fn, 'message', 'pixCharge.R9', 140, $text, 'pixCharge.R2');
    }

    /** The closing members: `chave`, then `solicitacaoPagador` when there is a message (pixCharge.R3). */
    private static function closing(string $receiver, ?string $message): string
    {
        return ',"chave":' . $receiver . ($message === null ? '' : ',"solicitacaoPagador":' . $message) . '}';
    }

    /**
     * A fine, interest, rebate or discount as its JSON object, with `modalidade` and `valorPerc` (pixCharge.R12 to R14).
     *
     * @param array{string, int} $pair
     */
    private static function charge(array $pair): string
    {
        return '{"modalidade":' . $pair[0] . ',"valorPerc":' . PixFields::money($pair[1]) . '}';
    }

    /**
     * The first day from `$day` on that counts: a business day that is no closed day. It stops at once past 9999-12-31.
     *
     * @param \Closure(int): bool $business
     * @param array<int, true> $closed
     */
    private static function open(int $day, \Closure $business, array $closed): int
    {
        while (Isodate::inRange($day) && (!$business($day) || isset($closed[$day]))) {
            $day++;
        }

        return $day;
    }
}
