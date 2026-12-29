<?php

declare(strict_types=1);

namespace BrasilInterface;

use BrasilInterface\Internal\Isodate;
use BrasilInterface\Internal\Normalise;
use BrasilInterface\Internal\PixBody;
use BrasilInterface\Internal\PixFields;

/**
 * Pix Automatico: the JSON bodies of a recurrence, its confirmation and its charges, and the notices the PSP sends (pixAutomatic.R1
 * to R16). The library sends and receives nothing: the HTTP client and the server are yours.
 */
final class PixAutomatic
{
    private const ID = '/\AR([RN])([0-9A-Z]{8})([0-9]{4})([0-9]{2})([0-9]{2})[0-9A-Za-z]{11}\z/'; // R1
    private const TIME = '/\A([0-9]{4}-[0-9]{2}-[0-9]{2})T(?:[01][0-9]|2[0-3]):[0-5][0-9]:[0-5][0-9](?:\.[0-9]+)?'
        . '(?:Z|[+-](?:[01][0-9]|2[0-3]):[0-5][0-9])\z/'; // R10
    private const ISPB = '/\A[0-9A-Z]{8}\z/'; // R11
    private const LOCATION = '/\A[0-9]{1,16}\z/'; // R8
    private const MAX_LOCATION = 9007199254740991; // R8: the largest safe integer
    private const FREQUENCIES = ['SEMANAL', 'MENSAL', 'TRIMESTRAL', 'SEMESTRAL', 'ANUAL'];
    private const POLICIES = ['NAO_PERMITE', 'PERMITE_3R_7D'];
    private const ACCOUNT_TYPES = ['CORRENTE', 'POUPANCA', 'PAGAMENTO'];

    /** Whether the value is a well-formed recurrence id, `idRec` (pixAutomatic.R1). Never throws because of the value. */
    public static function isValidRecurrenceId(string $value): bool
    {
        return self::parts(Normalise::bounded($value) ?? '') !== null;
    }

    /**
     * What a recurrence id says: whether it allows a retry, the ISPB and the creation date (pixAutomatic.R2).
     *
     * @throws BrasilInterfaceException invalid_input for an id that {@see isValidRecurrenceId} refuses
     */
    public static function getRecurrenceInfo(string $value): RecurrenceIdInfo
    {
        $fn = 'pixAutomatic.getRecurrenceInfo';
        $m = self::parts(Normalise::bounded($value) ?? '')
            ?? throw new BrasilInterfaceException(ErrorKind::InvalidInput, $fn, "{$fn}: not a recurrence id", rule: 'pixAutomatic.R1');

        return new RecurrenceIdInfo(allowsRetry: $m[1] === 'R', ispb: $m[2], createdOn: "{$m[3]}-{$m[4]}-{$m[5]}");
    }

    /**
     * The JSON body that creates a recurrence, for `POST /rec` of the Pix API (pixAutomatic.R3). It sends nothing.
     *
     * @throws BrasilInterfaceException invalid_argument for the first field that is wrong
     */
    public static function buildRecurrence(RecurrenceInput $fields): string
    {
        $fn = 'pixAutomatic.buildRecurrence';
        PixFields::utf8($fn, 'pixAutomatic.R3', [
            'contract' => $fields->contract,
            'payerTaxId' => $fields->payerTaxId,
            'payerName' => $fields->payerName,
            'startDate' => $fields->startDate,
            'frequency' => $fields->frequency,
            'retryPolicy' => $fields->retryPolicy,
            'endDate' => $fields->endDate,
            'description' => $fields->description,
            'amount' => $fields->amount,
            'minimumAmount' => $fields->minimumAmount,
            'location' => $fields->location,
            'txid' => $fields->txid,
        ]);
        $contract = PixFields::text($fn, 'contract', 'pixAutomatic.R4', 35, $fields->contract);
        $document = PixFields::document($fn, $fields->payerTaxId, 'pixAutomatic.R4');
        $name = PixFields::text($fn, 'payerName', 'pixAutomatic.R4', 140, $fields->payerName);
        $start = self::day($fn, 'startDate', $fields->startDate);
        $frequency = PixFields::choice($fn, 'frequency', 'pixAutomatic.R5', self::FREQUENCIES, $fields->frequency);
        $policy = PixFields::choice($fn, 'retryPolicy', 'pixAutomatic.R5', self::POLICIES, $fields->retryPolicy);
        $end = '';
        if ($fields->endDate !== null) {
            if (self::day($fn, 'endDate', $fields->endDate) < $start) {
                throw PixFields::bad($fn, 'endDate', 'pixAutomatic.R6');
            }
            $end = '"dataFinal":"' . $fields->endDate . '",';
        }
        $object = '';
        if ($fields->description !== null) {
            $object = ',"objeto":' . PixFields::text($fn, 'description', 'pixAutomatic.R4', 35, $fields->description);
        }
        $value = self::value($fn, $fields->amount, $fields->minimumAmount);
        $loc = '';
        if ($fields->location !== null) {
            if (\preg_match(self::LOCATION, $fields->location) !== 1 || (int) $fields->location > self::MAX_LOCATION) {
                throw PixFields::bad($fn, 'location', 'pixAutomatic.R8');
            }
            $loc = ',"loc":' . (int) $fields->location;
        }
        $journey = '';
        if ($fields->txid !== null) {
            if (!PixCharge::isValidTxid($fields->txid) || Normalise::trimmed($fields->txid) !== $fields->txid) {
                throw PixFields::bad($fn, 'txid', 'pixAutomatic.R8');
            }
            $journey = ',"ativacao":{"dadosJornada":{"txid":"' . $fields->txid . '"}}';
        }

        $link = '"vinculo":{"contrato":' . $contract . ',"devedor":{' . $document . ',"nome":' . $name . '}' . $object . '}';
        $calendar = '"calendario":{"dataInicial":"' . $fields->startDate . '",' . $end . '"periodicidade":"' . $frequency . '"}';

        return '{' . $link . ',' . $calendar . $value . ',"politicaRetentativa":"' . $policy . '"' . $loc . $journey . '}';
    }

    /**
     * The JSON body that asks the payer to confirm a recurrence, for `POST /solicrec` of the Pix API (pixAutomatic.R3). It sends
     * nothing. The errors are those of {@see buildRecurrence}.
     *
     * @throws BrasilInterfaceException invalid_argument for the first field that is wrong
     */
    public static function buildConfirmation(ConfirmationInput $fields): string
    {
        $fn = 'pixAutomatic.buildConfirmation';
        PixFields::utf8($fn, 'pixAutomatic.R3', [
            'recurrenceId' => $fields->recurrenceId,
            'expiresAt' => $fields->expiresAt,
            'payerTaxId' => $fields->payerTaxId,
            'ispb' => $fields->ispb,
            'account' => $fields->account,
            'branch' => $fields->branch,
        ]);
        $id = self::id($fn, $fields->recurrenceId);
        if (\preg_match(self::TIME, $fields->expiresAt, $m) !== 1 || Isodate::parseDay($m[1]) === null) {
            throw PixFields::bad($fn, 'expiresAt', 'pixAutomatic.R10');
        }
        $document = PixFields::document($fn, $fields->payerTaxId, 'pixAutomatic.R11');
        if (\preg_match(self::ISPB, $fields->ispb) !== 1) {
            throw PixFields::bad($fn, 'ispb', 'pixAutomatic.R11');
        }
        $account = self::account($fn, $fields->account);
        $branch = self::member($fn, 'agencia', 'branch', 'pixAutomatic.R11', 4, $fields->branch);
        $calendar = '"calendario":{"dataExpiracaoSolicitacao":"' . $fields->expiresAt . '"}';

        return '{' . $id . ',' . $calendar . ',"destinatario":{' . $branch . $account . ',' . $document
            . ',"ispbParticipante":"' . $fields->ispb . '"}}';
    }

    /**
     * The JSON body of a charge of a recurrence, for `PUT /cobr/{txid}` or `POST /cobr` of the Pix API (pixAutomatic.R3). It sends
     * nothing. The errors are those of {@see buildRecurrence}.
     *
     * @throws BrasilInterfaceException invalid_argument for the first field that is wrong
     */
    public static function buildCharge(RecurringChargeInput $fields): string
    {
        $fn = 'pixAutomatic.buildCharge';
        PixFields::utf8($fn, 'pixAutomatic.R3', [
            'recurrenceId' => $fields->recurrenceId,
            'amount' => $fields->amount,
            'dueDate' => $fields->dueDate,
            'account' => $fields->account,
            'accountType' => $fields->accountType,
            'branch' => $fields->branch,
            'adjustToBusinessDay' => $fields->adjustToBusinessDay,
            'message' => $fields->message,
        ]);
        $id = self::id($fn, $fields->recurrenceId);
        $amount = PixFields::money(PixFields::hundredths($fn, 'amount', 'pixAutomatic.R7', $fields->amount));
        self::day($fn, 'dueDate', $fields->dueDate);
        $account = self::account($fn, $fields->account);
        $type = PixFields::choice($fn, 'accountType', 'pixAutomatic.R12', self::ACCOUNT_TYPES, $fields->accountType);
        $branch = self::member($fn, 'agencia', 'branch', 'pixAutomatic.R11', 4, $fields->branch);
        $adjust = PixFields::choice(
            $fn,
            'adjustToBusinessDay',
            'pixAutomatic.R13',
            ['true', 'false'],
            $fields->adjustToBusinessDay ?? 'true',
        );
        $message = self::member($fn, 'infoAdicional', 'message', 'pixAutomatic.R4', 140, $fields->message);

        return '{' . $id . ',' . $message . '"calendario":{"dataDeVencimento":"' . $fields->dueDate
            . '"},"valor":{"original":' . $amount . '},"ajusteDiaUtil":' . $adjust
            . ',"recebedor":{' . $branch . $account . ',"tipoConta":"' . $type . '"}}';
    }

    /**
     * The recurrences of a notification, in order (pixAutomatic.R15). Throws invalid_input (R14, R15) for a body that is not the JSON
     * of a recurrence notification.
     *
     * @return list<RecurrenceNotice>
     */
    public static function getRecurrences(string $body): array
    {
        $read = new PixBody('pixAutomatic.getRecurrences', 'pixAutomatic.R14');
        $items = $read->list($read->parse($body), 'recs', 'pixAutomatic.R15') ?? throw $read->bad('recs', 'pixAutomatic.R15');

        return \array_map(static fn(\stdClass $item): RecurrenceNotice => self::notice($read, $item), $items);
    }

    /**
     * The recurring charges of a notification, in order (pixAutomatic.R16). The errors are those of {@see getRecurrences}.
     *
     * @return list<RecurringChargeNotice>
     */
    public static function getCharges(string $body): array
    {
        $read = new PixBody('pixAutomatic.getCharges', 'pixAutomatic.R14');
        $items = $read->list($read->parse($body), 'cobsr', 'pixAutomatic.R16') ?? throw $read->bad('cobsr', 'pixAutomatic.R16');

        return \array_map(static function (\stdClass $item) use ($read): RecurringChargeNotice {
            $notice = self::notice($read, $item);

            return new RecurringChargeNotice(
                recurrenceId: $notice->recurrenceId,
                status: $notice->status,
                reasonCode: $notice->reasonCode,
                reason: $notice->reason,
                txid: $read->text($item, 'txid'),
                amount: $read->optionalAmount($read->child($item, 'valor'), 'original'),
            );
        }, $items);
    }

    /**
     * The groups of a recurrence id that is valid, or null (pixAutomatic.R1): the retry flag, the ISPB, and the year, month and day.
     *
     * @return array<int, string>|null
     */
    private static function parts(string $id): ?array
    {
        if (\preg_match(self::ID, $id, $m) !== 1 || Isodate::parseDay("{$m[3]}-{$m[4]}-{$m[5]}") === null) {
            return null;
        }

        return $m;
    }

    /** The recurrence id, trimmed, as `"idRec"` (pixAutomatic.R9). */
    private static function id(string $fn, string $value): string
    {
        if (!self::isValidRecurrenceId($value)) {
            throw PixFields::bad($fn, 'recurrenceId', 'pixAutomatic.R9');
        }

        return '"idRec":"' . Normalise::trimmed($value) . '"';
    }

    /** A day that exists, from its `YYYY-MM-DD` text, as its day number (pixAutomatic.R6). */
    private static function day(string $fn, string $field, string $text): int
    {
        return Isodate::parseDay($text) ?? throw PixFields::bad($fn, $field, 'pixAutomatic.R6');
    }

    /** The account, as `"conta"` (pixAutomatic.R11). */
    private static function account(string $fn, string $value): string
    {
        return '"conta":' . PixFields::text($fn, 'account', 'pixAutomatic.R11', 20, $value);
    }

    /** `"json":"text",` for a field that is present, or '' (the rules of the field). */
    private static function member(string $fn, string $json, string $field, string $rule, int $max, ?string $text): string
    {
        return $text === null ? '' : '"' . $json . '":' . PixFields::text($fn, $field, $rule, $max, $text) . ',';
    }

    /**
     * The `valor` member, with its comma: the fixed amount, or the lowest maximum when the amount varies, or '' (pixAutomatic.R7).
     */
    private static function value(string $fn, ?string $fixed, ?string $floor): string
    {
        $amount = $fixed === null ? null : PixFields::hundredths($fn, 'amount', 'pixAutomatic.R7', $fixed);
        if ($floor === null) {
            return $amount === null ? '' : ',"valor":{"valorRec":' . PixFields::money($amount) . '}';
        }
        $minimum = PixFields::hundredths($fn, 'minimumAmount', 'pixAutomatic.R7', $floor);
        if ($amount !== null) {
            throw PixFields::bad($fn, 'minimumAmount', 'pixAutomatic.R7');
        }

        return ',"valor":{"valorMinimoRecebedor":' . PixFields::money($minimum) . '}';
    }

    /**
     * What both notices have (pixAutomatic.R14): the id and the status, and the reason of the end, from `encerramento.rejeicao` when
     * that is not empty, else from `encerramento.cancelamento`.
     */
    private static function notice(PixBody $read, \stdClass $item): RecurrenceNotice
    {
        $end = $read->child($item, 'encerramento');
        $rejection = $read->child($end, 'rejeicao');
        $why = \get_object_vars($rejection) !== [] ? $rejection : $read->child($end, 'cancelamento');

        return new RecurrenceNotice(
            recurrenceId: $read->text($item, 'idRec'),
            status: $read->text($item, 'status'),
            reasonCode: $read->optional($why, 'codigo'),
            reason: $read->optional($why, 'descricao'),
        );
    }
}
