<?php

declare(strict_types=1);

namespace BrasilInterface\Apis;

use BrasilInterface\Apis\Internal\Http;
use BrasilInterface\Apis\Internal\Item;
use BrasilInterface\Apis\Internal\Text;

/** Câmara dos Deputados Dados Abertos API v2 client (camara.R1 to R10). */
final class Camara
{
    private const BASE_URL = 'https://dadosabertos.camara.leg.br';
    private const MAX_ID = 9007199254740991;
    private const MIN_YEAR = 1900;
    private const MAX_YEAR = 2199;

    /**
     * List federal deputies of one UF (up to 100 per call).
     *
     * @return list<DeputySummary>
     */
    public static function listDeputies(
        string $uf,
        ?string $baseUrl = null,
        int|float $timeout = 10,
        ?string $userAgent = null,
    ): array {
        $fn = 'camara.listDeputies';
        $client = Http::client($fn, self::BASE_URL, $baseUrl, $timeout, $userAgent);
        $code = Text::ufOf($fn, $uf);
        $path = "/api/v2/deputados?siglaUf={$code}&itens=100&ordem=ASC&ordenarPor=nome";
        $body = Http::getJson($client, $path, keepNumbers: true, notFoundRule: 'camara.R8');

        return (new Item($fn, $body, $client->numberKey))->item('dados')->map(static fn(Item $row): DeputySummary => self::deputySummaryOf($row));
    }

    /** Public details of one deputy by id, or null on HTTP 404. */
    public static function getDeputy(
        mixed $deputyId,
        ?string $baseUrl = null,
        int|float $timeout = 10,
        ?string $userAgent = null,
    ): ?Deputy {
        $fn = 'camara.getDeputy';
        $client = Http::client($fn, self::BASE_URL, $baseUrl, $timeout, $userAgent);
        $id = self::checkIntArg($fn, 'deputyId', $deputyId, 1, self::MAX_ID, 'camara.R2');
        $reply = Http::get($client, "/api/v2/deputados/{$id}");
        if ($reply->status === 404) {
            return null;
        }
        $body = Http::decodeKeepingNumbers($client, $reply->body);

        return self::deputyOf((new Item($fn, $body, $client->numberKey))->item('dados'));
    }

    /** List one page of legislative bills by type code, year and page (up to 100 per call). */
    public static function listBills(
        string $billType,
        mixed $year,
        mixed $page,
        ?string $baseUrl = null,
        int|float $timeout = 10,
        ?string $userAgent = null,
    ): BillPage {
        $fn = 'camara.listBills';
        $client = Http::client($fn, self::BASE_URL, $baseUrl, $timeout, $userAgent);
        $kind = self::billTypeOf($fn, $billType);
        $validYear = self::checkIntArg($fn, 'year', $year, self::MIN_YEAR, self::MAX_YEAR, 'camara.R3');
        $validPage = self::pageArg($fn, $page);
        $path = "/api/v2/proposicoes?siglaTipo={$kind}&ano={$validYear}&pagina={$validPage}&itens=100&ordem=ASC&ordenarPor=id";
        $body = Http::getJson($client, $path, keepNumbers: true, notFoundRule: 'camara.R8');
        $root = new Item($fn, $body, $client->numberKey);

        $items = $root->item('dados')->map(static fn(Item $row): BillSummary => self::billSummaryOf($row));

        return new BillPage(items: $items, hasMore: self::hasNextLink($root));
    }

    /** Public details of one legislative bill by id, or null on HTTP 404. */
    public static function getBill(
        mixed $billId,
        ?string $baseUrl = null,
        int|float $timeout = 10,
        ?string $userAgent = null,
    ): ?Bill {
        $fn = 'camara.getBill';
        $client = Http::client($fn, self::BASE_URL, $baseUrl, $timeout, $userAgent);
        $id = self::checkIntArg($fn, 'billId', $billId, 1, self::MAX_ID, 'camara.R2');
        $reply = Http::get($client, "/api/v2/proposicoes/{$id}");
        if ($reply->status === 404) {
            return null;
        }
        $body = Http::decodeKeepingNumbers($client, $reply->body);

        return self::billOf((new Item($fn, $body, $client->numberKey))->item('dados'));
    }

    private static function pageArg(string $fn, mixed $value): int
    {
        if (!\is_int($value)) {
            throw new BrasilInterfaceApiException(ApiErrorKind::InvalidInput, $fn, "{$fn}: page must be an integer", rule: 'camara.R3', field: 'page');
        }

        return self::checkIntArg($fn, 'page', $value, 1, self::MAX_ID, 'camara.R3');
    }

    private static function hasNextLink(Item $body): bool
    {
        return \in_array('next', $body->item('links')->map(static fn(Item $link): string => $link->text('rel')), true);
    }

    private static function checkIntArg(string $fn, string $field, mixed $value, int $lo, int $hi, string $rule): int
    {
        if (!\is_int($value) || $value < $lo || $value > $hi) {
            throw BrasilInterfaceApiException::badArgument($fn, $field, $rule, "{$field} is out of range");
        }

        return $value;
    }

    private static function billTypeOf(string $fn, string $value): string
    {
        if (!Text::withinCap($value)) {
            throw BrasilInterfaceApiException::badArgument($fn, 'billType', 'camara.R3', 'billType is over 256 code points');
        }
        if (!Text::wellFormed($value)) {
            throw new BrasilInterfaceApiException(ApiErrorKind::InvalidInput, $fn, "{$fn}: billType is not valid text", rule: 'camara.R3', field: 'billType');
        }
        $code = \strtoupper(Text::trimmed($value));
        if (\preg_match('/\A[A-Z]{1,10}\z/', $code) !== 1) {
            throw BrasilInterfaceApiException::badArgument($fn, 'billType', 'camara.R3', 'billType must be 1 to 10 ASCII letters');
        }

        return $code;
    }

    /** A whole number from $lo to 2^53 - 1, from the text of the JSON number, so `144.0` is 144 (DEC-585). */
    private static function reqInt(Item $row, string $name, int $lo): int
    {
        $text = $row->decimal($name);
        if (!\ctype_digit($text) || (float) $text > self::MAX_ID || (int) $text < $lo) {
            throw Http::upstream($row->fn, 'the reply has an unknown shape');
        }

        return (int) $text;
    }

    private static function deputySummaryOf(Item $row): DeputySummary
    {
        return new DeputySummary(
            id: self::reqInt($row, 'id', 1),
            name: $row->text('nome'),
            party: $row->text('siglaPartido'),
            uf: $row->text('siglaUf'),
            legislature: self::reqInt($row, 'idLegislatura', 0),
            photo: $row->optText('urlFoto'),
            email: $row->optText('email'),
        );
    }

    private static function deputyOf(Item $row): Deputy
    {
        $status = $row->item('ultimoStatus');
        $email = $status->optText('email');
        $cabinet = $status->optItem('gabinete');
        if ($email === null && $cabinet !== null) {
            $email = $cabinet->optText('email');
        }

        return new Deputy(
            id: self::reqInt($row, 'id', 1),
            name: $status->text('nome'),
            civilName: $row->text('nomeCivil'),
            party: $status->text('siglaPartido'),
            uf: $status->text('siglaUf'),
            legislature: self::reqInt($status, 'idLegislatura', 0),
            status: $status->optText('situacao'),
            email: $email,
            photo: $status->optText('urlFoto'),
            education: $row->optText('escolaridade'),
            birthUf: $row->optText('ufNascimento'),
            birthCity: $row->optText('municipioNascimento'),
            website: $row->optText('urlWebsite'),
        );
    }

    private static function billSummaryOf(Item $row): BillSummary
    {
        return new BillSummary(
            id: self::reqInt($row, 'id', 1),
            billType: $row->text('siglaTipo'),
            typeCode: self::reqInt($row, 'codTipo', 0),
            number: self::reqInt($row, 'numero', 0),
            year: self::reqInt($row, 'ano', 0),
            summary: $row->text('ementa'),
            presentedAt: $row->optText('dataApresentacao'),
        );
    }

    private static function billOf(Item $row): Bill
    {
        $proc = $row->optItem('statusProposicao');

        return new Bill(
            id: self::reqInt($row, 'id', 1),
            billType: $row->text('siglaTipo'),
            typeCode: self::reqInt($row, 'codTipo', 0),
            number: self::reqInt($row, 'numero', 0),
            year: self::reqInt($row, 'ano', 0),
            summary: $row->text('ementa'),
            presentedAt: $row->optText('dataApresentacao'),
            typeDescription: $row->optText('descricaoTipo'),
            detailedSummary: $row->optText('ementaDetalhada'),
            keywords: $row->optText('keywords'),
            status: $proc?->optText('descricaoSituacao'),
            statusBody: $proc?->optText('siglaOrgao'),
            fullText: $row->optText('urlInteiroTeor'),
        );
    }
}
