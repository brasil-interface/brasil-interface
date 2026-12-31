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
        $body = Http::getJson($client, $path, notFoundRule: 'camara.R8', signed: true);
        $dados = self::dadosOf($fn, $body);
        if (!\is_array($dados)) {
            throw Http::upstream($fn, 'the reply has an unknown shape');
        }

        return \array_values(\array_map(static fn(mixed $row): DeputySummary => self::deputySummaryOf($fn, $row), $dados));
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
        $body = Http::decodeSigned($reply->body);

        return self::deputyOf($fn, self::dadosOf($fn, $body));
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
        $body = Http::getJson($client, $path, notFoundRule: 'camara.R8', signed: true);
        $dados = self::dadosOf($fn, $body);
        if (!\is_array($dados)) {
            throw Http::upstream($fn, 'the reply has an unknown shape');
        }
        /** @var \stdClass $body */
        $hasMore = self::hasNextLink($fn, $body);
        $items = \array_values(\array_map(static fn(mixed $row): BillSummary => self::billSummaryOf($fn, $row), $dados));

        return new BillPage(items: $items, hasMore: $hasMore);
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
        $body = Http::decodeSigned($reply->body);

        return self::billOf($fn, self::dadosOf($fn, $body));
    }

    private static function pageArg(string $fn, mixed $value): int
    {
        if (!\is_int($value)) {
            throw new BrasilInterfaceApiException(ApiErrorKind::InvalidInput, $fn, "{$fn}: page must be an integer", rule: 'camara.R3', field: 'page');
        }

        return self::checkIntArg($fn, 'page', $value, 1, self::MAX_ID, 'camara.R3');
    }

    private static function hasNextLink(string $fn, \stdClass $body): bool
    {
        if (!\property_exists($body, 'links') || !\is_array($body->links)) {
            throw Http::upstream($fn, 'the reply has an unknown shape');
        }
        $hasNext = false;
        foreach ($body->links as $entry) {
            if (!$entry instanceof \stdClass || !\property_exists($entry, 'rel') || !\is_string($entry->rel)) {
                throw Http::upstream($fn, 'the reply has an unknown shape');
            }
            if ($entry->rel === 'next') {
                $hasNext = true;
            }
        }

        return $hasNext;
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

    private static function dadosOf(string $fn, mixed $body): mixed
    {
        if (!$body instanceof \stdClass || !\property_exists($body, 'dados')) {
            throw Http::upstream($fn, 'the reply has an unknown shape');
        }

        return $body->dados;
    }

    private static function reqInt(string $fn, \stdClass $raw, string $name, int $lo): int
    {
        if (!\property_exists($raw, $name) || !\is_int($raw->{$name})) {
            throw Http::upstream($fn, 'the reply has an unknown shape');
        }
        $value = $raw->{$name};
        if ($value < $lo || $value > self::MAX_ID) {
            throw Http::upstream($fn, 'the reply has an unknown shape');
        }

        return $value;
    }

    private static function optStr(string $fn, \stdClass $raw, string $name): ?string
    {
        if (!\property_exists($raw, $name)) {
            throw Http::upstream($fn, 'the reply has an unknown shape');
        }
        $val = $raw->{$name};
        if ($val === null) {
            return null;
        }
        if (!\is_string($val)) {
            throw Http::upstream($fn, 'the reply has an unknown shape');
        }

        return $val;
    }

    private static function optObj(string $fn, \stdClass $raw, string $name): ?\stdClass
    {
        if (!\property_exists($raw, $name)) {
            throw Http::upstream($fn, 'the reply has an unknown shape');
        }
        $val = $raw->{$name};
        if ($val === null) {
            return null;
        }
        if (!$val instanceof \stdClass) {
            throw Http::upstream($fn, 'the reply has an unknown shape');
        }

        return $val;
    }

    private static function deputySummaryOf(string $fn, mixed $value): DeputySummary
    {
        if (!$value instanceof \stdClass) {
            throw Http::upstream($fn, 'the reply has an unknown shape');
        }
        $row = new Item($fn, $value);

        return new DeputySummary(
            id: self::reqInt($fn, $value, 'id', 1),
            name: $row->text('nome'),
            party: $row->text('siglaPartido'),
            uf: $row->text('siglaUf'),
            legislature: self::reqInt($fn, $value, 'idLegislatura', 0),
            photo: self::optStr($fn, $value, 'urlFoto'),
            email: self::optStr($fn, $value, 'email'),
        );
    }

    private static function deputyOf(string $fn, mixed $value): Deputy
    {
        if (!$value instanceof \stdClass) {
            throw Http::upstream($fn, 'the reply has an unknown shape');
        }
        $status = self::optObj($fn, $value, 'ultimoStatus');
        if ($status === null) {
            throw Http::upstream($fn, 'the reply has an unknown shape');
        }
        $row = new Item($fn, $value);
        $stItem = new Item($fn, $status);
        $email = self::optStr($fn, $status, 'email');
        $cabinet = self::optObj($fn, $status, 'gabinete');
        if ($email === null && $cabinet !== null) {
            $email = self::optStr($fn, $cabinet, 'email');
        }

        return new Deputy(
            id: self::reqInt($fn, $value, 'id', 1),
            name: $stItem->text('nome'),
            civilName: $row->text('nomeCivil'),
            party: $stItem->text('siglaPartido'),
            uf: $stItem->text('siglaUf'),
            legislature: self::reqInt($fn, $status, 'idLegislatura', 0),
            status: self::optStr($fn, $status, 'situacao'),
            email: $email,
            photo: self::optStr($fn, $status, 'urlFoto'),
            education: self::optStr($fn, $value, 'escolaridade'),
            birthUf: self::optStr($fn, $value, 'ufNascimento'),
            birthCity: self::optStr($fn, $value, 'municipioNascimento'),
            website: self::optStr($fn, $value, 'urlWebsite'),
        );
    }

    private static function billSummaryOf(string $fn, mixed $value): BillSummary
    {
        if (!$value instanceof \stdClass) {
            throw Http::upstream($fn, 'the reply has an unknown shape');
        }
        $row = new Item($fn, $value);

        return new BillSummary(
            id: self::reqInt($fn, $value, 'id', 1),
            billType: $row->text('siglaTipo'),
            typeCode: self::reqInt($fn, $value, 'codTipo', 0),
            number: self::reqInt($fn, $value, 'numero', 0),
            year: self::reqInt($fn, $value, 'ano', 0),
            summary: $row->text('ementa'),
            presentedAt: self::optStr($fn, $value, 'dataApresentacao'),
        );
    }

    private static function billOf(string $fn, mixed $value): Bill
    {
        if (!$value instanceof \stdClass) {
            throw Http::upstream($fn, 'the reply has an unknown shape');
        }
        $row = new Item($fn, $value);
        $proc = self::optObj($fn, $value, 'statusProposicao');

        return new Bill(
            id: self::reqInt($fn, $value, 'id', 1),
            billType: $row->text('siglaTipo'),
            typeCode: self::reqInt($fn, $value, 'codTipo', 0),
            number: self::reqInt($fn, $value, 'numero', 0),
            year: self::reqInt($fn, $value, 'ano', 0),
            summary: $row->text('ementa'),
            presentedAt: self::optStr($fn, $value, 'dataApresentacao'),
            typeDescription: self::optStr($fn, $value, 'descricaoTipo'),
            detailedSummary: self::optStr($fn, $value, 'ementaDetalhada'),
            keywords: self::optStr($fn, $value, 'keywords'),
            status: $proc === null ? null : self::optStr($fn, $proc, 'descricaoSituacao'),
            statusBody: $proc === null ? null : self::optStr($fn, $proc, 'siglaOrgao'),
            fullText: self::optStr($fn, $value, 'urlInteiroTeor'),
        );
    }
}
