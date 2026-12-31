<?php

declare(strict_types=1);

namespace BrasilInterface\Apis;

use BrasilInterface\Apis\Internal\Http;
use BrasilInterface\Apis\Internal\Isodate;
use BrasilInterface\Apis\Internal\Item;
use BrasilInterface\Apis\Internal\Refusal;
use BrasilInterface\Apis\Internal\Text;

/**
 * PNCP (Portal Nacional de Contratações Públicas) public API client (pncp.R1 to R9).
 *
 * Endpoint discovery referenced github.com/Mcp-Brasil/mcp-brasil (MIT); no code was copied.
 */
final class Pncp
{
    private const BASE_URL = 'https://pncp.gov.br';
    private const PAGE_SIZE = 10;
    private const MODALITY_MAX = 9999;
    private const WHOLE_MAX = 9007199254740991;
    private const ISO_DATE = '/\A[0-9]{4}-[0-9]{2}-[0-9]{2}\z/';
    private const WHOLE = '/\A[0-9]+\z/';
    private const CNPJ_DIGITS = '/\A[0-9A-Za-z]{12}[0-9]{2}\z/';

    /**
     * Lists one page of public procurement notices published on PNCP.
     *
     * @throws BrasilInterfaceApiException
     */
    public static function listTenders(
        TenderQuery $query,
        ?string $baseUrl = null,
        int|float $timeout = 10,
        ?string $userAgent = null,
    ): TenderPage {
        $fn = 'pncp.listTenders';
        $client = Http::client($fn, self::BASE_URL, $baseUrl, $timeout, $userAgent);
        [$start, $end, $modality, $page] = self::parseQuery($fn, $query);
        $path = "/api/consulta/v1/contratacoes/publicacao?dataInicial={$start}&dataFinal={$end}"
            . "&codigoModalidadeContratacao={$modality}&pagina={$page}&tamanhoPagina=" . self::PAGE_SIZE;
        $reply = Http::get($client, $path);
        if ($reply->status === 404) {
            throw new BrasilInterfaceApiException(ApiErrorKind::NotFound, $fn, "{$fn}: HTTP 404", rule: 'pncp.R7');
        }
        if ($reply->status === 204) {
            return new TenderPage([], false);
        }
        $body = Http::decodeKeepingNumbers($client, $reply->body);
        if (!$body instanceof \stdClass || !\property_exists($body, 'data') || !\is_array($body->data)) {
            throw Http::upstream($fn, 'the reply has an unknown shape');
        }
        $items = [];
        foreach ($body->data as $row) {
            $items[] = self::tenderOf($fn, $row, $client->numberKey);
        }

        return new TenderPage($items, self::hasMoreOf($fn, $body, $client->numberKey));
    }

    /**
     * Looks up public metadata for a government organ by CNPJ, or null on HTTP 404.
     *
     * @throws BrasilInterfaceApiException
     */
    public static function getOrgan(
        string $cnpj,
        ?string $baseUrl = null,
        int|float $timeout = 10,
        ?string $userAgent = null,
    ): ?Organ {
        $fn = 'pncp.getOrgan';
        $client = Http::client($fn, self::BASE_URL, $baseUrl, $timeout, $userAgent);
        $digits = self::cnpjOf($fn, $cnpj);
        $reply = Http::get($client, "/api/pncp/v1/orgaos/{$digits}", new Refusal('cnpj', 'pncp.R5'));
        if ($reply->status === 404) {
            return null;
        }
        $body = \json_decode($reply->body);
        if (!$body instanceof \stdClass) {
            throw Http::upstream($fn, 'the reply has an unknown shape');
        }
        $item = new Item($fn, $body);

        return new Organ(
            $item->text('cnpj'),
            $item->text('razaoSocial'),
            self::optStr($body, $item, 'nomeFantasia'),
            self::optStr($body, $item, 'codigoNaturezaJuridica'),
            self::optStr($body, $item, 'descricaoNaturezaJuridica'),
            self::optStr($body, $item, 'esferaId'),
            self::optStr($body, $item, 'poderId'),
            self::optStr($body, $item, 'situacaoCadastral'),
            self::boolOf($fn, $body, 'statusAtivo'),
            self::boolOf($fn, $body, 'validado'),
        );
    }

    /** @return array{string, string, int, int} */
    private static function parseQuery(string $fn, TenderQuery $query): array
    {
        $start = self::parseDate($fn, 'startDate', $query->startDate);
        $end = self::parseDate($fn, 'endDate', $query->endDate);
        if ($query->modality < 1 || $query->modality > self::MODALITY_MAX) {
            throw BrasilInterfaceApiException::badArgument($fn, 'modality', 'pncp.R2', 'modality must be in [1, 9999]');
        }
        $page = $query->page ?? 1;
        if ($page < 1 || $page > self::WHOLE_MAX) {
            throw BrasilInterfaceApiException::badArgument($fn, 'page', 'pncp.R2', 'page must be in [1, 2^53 - 1]');
        }
        if ($start > $end) {
            throw BrasilInterfaceApiException::badArgument($fn, 'endDate', 'pncp.R2', 'endDate must be on or after startDate');
        }

        return [\str_replace('-', '', $query->startDate), \str_replace('-', '', $query->endDate), $query->modality, $page];
    }

    private static function parseDate(string $fn, string $field, string $value): int
    {
        if (\preg_match(self::ISO_DATE, $value) !== 1) {
            throw new BrasilInterfaceApiException(ApiErrorKind::InvalidInput, $fn, "{$fn}: not an ISO date", rule: 'pncp.R2', field: $field);
        }
        $day = Isodate::parseDay($value);
        if ($day === null) {
            throw new BrasilInterfaceApiException(ApiErrorKind::InvalidInput, $fn, "{$fn}: not an ISO date", rule: 'pncp.R2', field: $field);
        }

        return $day;
    }

    private static function cnpjOf(string $fn, string $value): string
    {
        if (!Text::withinCap($value)) {
            throw BrasilInterfaceApiException::badArgument($fn, 'cnpj', 'pncp.R5', 'cnpj is over 256 code points');
        }
        if (!Text::wellFormed($value)) {
            throw new BrasilInterfaceApiException(ApiErrorKind::InvalidInput, $fn, "{$fn}: invalid text", rule: 'pncp.R5', field: 'cnpj');
        }
        $digits = \str_replace(['.', '/', '-', ' '], '', Text::trimmed($value));
        if (\preg_match(self::CNPJ_DIGITS, $digits) !== 1) {
            throw BrasilInterfaceApiException::badArgument($fn, 'cnpj', 'pncp.R5', 'cnpj must be 12 alphanumeric characters and 2 digits');
        }

        return \strtoupper($digits);
    }

    private static function tenderOf(string $fn, mixed $raw, string $numberKey): Tender
    {
        if (!$raw instanceof \stdClass) {
            throw Http::upstream($fn, 'the reply has an unknown shape');
        }
        $item = new Item($fn, $raw, $numberKey);
        $organ = $item->item('orgaoEntidade');
        $unit = $item->item('unidadeOrgao');
        $estimated = !\property_exists($raw, 'valorTotalEstimado') || $raw->valorTotalEstimado === null
            ? null
            : $item->decimal('valorTotalEstimado');

        return new Tender(
            $item->text('numeroControlePNCP'),
            $item->text('numeroCompra'),
            self::wholeOf($fn, $raw->anoCompra ?? null, $numberKey),
            self::optStr($raw, $item, 'processo'),
            $organ->text('cnpj'),
            $organ->text('razaoSocial'),
            $unit->text('nomeUnidade'),
            $unit->text('municipioNome'),
            $unit->text('ufSigla'),
            self::wholeOf($fn, $raw->modalidadeId ?? null, $numberKey),
            $item->text('modalidadeNome'),
            $item->text('situacaoCompraNome'),
            $item->text('objetoCompra'),
            $estimated,
            $item->text('dataPublicacaoPncp'),
        );
    }

    private static function hasMoreOf(string $fn, \stdClass $body, string $numberKey): bool
    {
        if (\property_exists($body, 'paginasRestantes') && $body->paginasRestantes !== null) {
            return self::wholeOf($fn, $body->paginasRestantes, $numberKey) > 0;
        }
        if (\property_exists($body, 'numeroPagina') && \property_exists($body, 'totalPaginas')) {
            return self::wholeOf($fn, $body->numeroPagina, $numberKey) < self::wholeOf($fn, $body->totalPaginas, $numberKey);
        }

        throw Http::upstream($fn, 'the reply has an unknown shape');
    }

    private static function wholeOf(string $fn, mixed $value, string $numberKey): int
    {
        if (!$value instanceof \stdClass) {
            throw Http::upstream($fn, 'the reply has an unknown shape');
        }
        $vars = \get_object_vars($value);
        $text = $vars[$numberKey] ?? null;
        if (\count($vars) !== 1 || !\is_string($text) || \preg_match(self::WHOLE, $text) !== 1) {
            throw Http::upstream($fn, 'the reply has an unknown shape');
        }
        $int = \filter_var($text, \FILTER_VALIDATE_INT);
        if ($int === false || $int > self::WHOLE_MAX) {
            throw Http::upstream($fn, 'the reply has an unknown shape');
        }

        return $int;
    }

    private static function optStr(\stdClass $row, Item $item, string $key): ?string
    {
        return !\property_exists($row, $key) || $row->{$key} === null ? null : $item->text($key);
    }

    private static function boolOf(string $fn, \stdClass $row, string $key): bool
    {
        if (!\property_exists($row, $key) || !\is_bool($row->{$key})) {
            throw Http::upstream($fn, 'the reply has an unknown shape');
        }

        return $row->{$key};
    }
}
