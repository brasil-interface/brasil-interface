<?php

declare(strict_types=1);

namespace BrasilInterface\Apis;

use BrasilInterface\Apis\Internal\Http;
use BrasilInterface\Apis\Internal\Item;
use BrasilInterface\Apis\Internal\Text;

/** Banco Central Olinda taxaJuros v2 interest rate clients (bcbRates.R1 to R11). */
final class BcbRates
{
    private const BASE_URL = 'https://olinda.bcb.gov.br';
    private const HOME_PATH = '/olinda/servico/taxaJuros/versao/v2/odata/TaxasJurosMensalPorMes';
    private const DAILY_PATH = '/olinda/servico/taxaJuros/versao/v2/odata/TaxasJurosDiariaPorInicioPeriodo';
    private const PERIODS_PATH = '/olinda/servico/taxaJuros/versao/v2/odata/ConsultaDatas';
    private const PAGE_SIZE = 100;
    private const MAX_PAGE = 10_000_000;
    private const FN_HOME = 'bcbRates.listHomeLoanRates';
    private const FN_DAILY = 'bcbRates.listDailyRates';
    private const FN_PERIODS = 'bcbRates.listDailyPeriods';

    /**
     * Lists one page of up to 100 monthly home-loan average rates (not a credit offer).
     *
     * @throws BrasilInterfaceApiException
     */
    public static function listHomeLoanRates(
        HomeLoanRatesQuery $query,
        ?string $baseUrl = null,
        int|float $timeout = 10,
        ?string $userAgent = null,
    ): HomeLoanRatePage {
        $client = Http::client(self::FN_HOME, self::BASE_URL, $baseUrl, $timeout, $userAgent);
        $yearMonth = self::checkText(self::FN_HOME, 'yearMonth', 'bcbRates.R1', $query->yearMonth);
        if (\preg_match('/^[0-9]{4}-(0[1-9]|1[0-2])$/', $yearMonth) !== 1) {
            throw BrasilInterfaceApiException::badArgument(self::FN_HOME, 'yearMonth', 'bcbRates.R1', 'yearMonth must match YYYY-MM');
        }
        $modality = $query->modality === null ? null : self::checkText(self::FN_HOME, 'modality', 'bcbRates.R2', $query->modality);
        $page = self::checkPage(self::FN_HOME, $query->page);
        $filter = 'anoMes%20eq%20%27' . self::odataLiteral($yearMonth) . '%27';
        if ($modality !== null) {
            $filter .= '%20and%20Modalidade%20eq%20%27' . self::odataLiteral($modality) . '%27';
        }
        $path = self::HOME_PATH . "?\$filter={$filter}&\$top=" . (self::PAGE_SIZE + 1) . '&$skip=' . (($page - 1) * self::PAGE_SIZE) . '&$format=json';
        $rows = \array_map(static fn(mixed $row): HomeLoanRate => self::homeLoanRateOf($row, $client->numberKey), self::fetchValues($client, self::FN_HOME, $path));
        $hasMore = \count($rows) > self::PAGE_SIZE;

        return new HomeLoanRatePage(items: $hasMore ? \array_slice($rows, 0, self::PAGE_SIZE) : $rows, hasMore: $hasMore);
    }

    /**
     * Lists one page of up to 100 daily average interest rates (not a credit offer).
     *
     * @throws BrasilInterfaceApiException
     */
    public static function listDailyRates(
        DailyRatesQuery $query,
        ?string $baseUrl = null,
        int|float $timeout = 10,
        ?string $userAgent = null,
    ): DailyRatePage {
        $client = Http::client(self::FN_DAILY, self::BASE_URL, $baseUrl, $timeout, $userAgent);
        $startDate = self::checkText(self::FN_DAILY, 'startDate', 'bcbRates.R9', $query->startDate);
        if (!self::isIsoDate($startDate)) {
            throw BrasilInterfaceApiException::badArgument(self::FN_DAILY, 'startDate', 'bcbRates.R9', 'startDate must be a real YYYY-MM-DD');
        }
        $segment = $query->segment === null ? null : self::checkText(self::FN_DAILY, 'segment', 'bcbRates.R9', $query->segment);
        $modality = $query->modality === null ? null : self::checkText(self::FN_DAILY, 'modality', 'bcbRates.R2', $query->modality);
        $page = self::checkPage(self::FN_DAILY, $query->page);
        $filter = 'InicioPeriodo%20eq%20%27' . self::odataLiteral($startDate) . '%27';
        if ($segment !== null) {
            $filter .= '%20and%20Segmento%20eq%20%27' . self::odataLiteral($segment) . '%27';
        }
        if ($modality !== null) {
            $filter .= '%20and%20Modalidade%20eq%20%27' . self::odataLiteral($modality) . '%27';
        }
        $path = self::DAILY_PATH . "?\$filter={$filter}&\$top=" . (self::PAGE_SIZE + 1) . '&$skip=' . (($page - 1) * self::PAGE_SIZE) . '&$format=json';
        $rows = \array_map(static fn(mixed $row): DailyRate => self::dailyRateOf($row, $client->numberKey), self::fetchValues($client, self::FN_DAILY, $path));
        $hasMore = \count($rows) > self::PAGE_SIZE;

        return new DailyRatePage(items: $hasMore ? \array_slice($rows, 0, self::PAGE_SIZE) : $rows, hasMore: $hasMore);
    }

    /**
     * Lists available daily periods from ConsultaDatas (newest first).
     *
     * @return list<DailyPeriod>
     * @throws BrasilInterfaceApiException
     */
    public static function listDailyPeriods(
        ?string $baseUrl = null,
        int|float $timeout = 10,
        ?string $userAgent = null,
    ): array {
        $client = Http::client(self::FN_PERIODS, self::BASE_URL, $baseUrl, $timeout, $userAgent);
        $path = self::PERIODS_PATH . '?$filter=tipoModalidade%20eq%20%27D%27&$orderby=inicioPeriodo%20desc&$format=json';
        $out = [];
        foreach (self::fetchValues($client, self::FN_PERIODS, $path) as $value) {
            if (!$value instanceof \stdClass) {
                throw Http::upstream(self::FN_PERIODS, 'the reply has an unknown shape');
            }
            $row = new Item(self::FN_PERIODS, $value, $client->numberKey);
            $out[] = new DailyPeriod(startDate: $row->text('inicioPeriodo'), endDate: $row->text('fimPeriodo'));
        }

        return $out;
    }

    /** @return list<mixed> */
    private static function fetchValues(Internal\Client $client, string $fn, string $path): array
    {
        $body = Http::getJson($client, $path, null, true, 'bcbRates.R6');
        $value = $body instanceof \stdClass ? ($body->value ?? null) : null;
        if (!\is_array($value)) {
            throw Http::upstream($fn, 'the reply has an unknown shape');
        }

        return \array_values($value);
    }

    private static function checkPage(string $fn, ?int $raw): int
    {
        $page = $raw ?? 1;
        if ($page < 1 || $page > self::MAX_PAGE) {
            throw BrasilInterfaceApiException::badArgument($fn, 'page', 'bcbRates.R3', 'page must be between 1 and ' . self::MAX_PAGE);
        }

        return $page;
    }

    private static function isIsoDate(string $text): bool
    {
        if (\preg_match('/^([0-9]{4})-([0-9]{2})-([0-9]{2})$/', $text, $m) !== 1) {
            return false;
        }

        return \checkdate((int) $m[2], (int) $m[3], (int) $m[1]);
    }

    private static function checkText(string $fn, string $field, string $rule, string $value): string
    {
        if (!Text::withinCap($value)) {
            throw BrasilInterfaceApiException::badArgument($fn, $field, $rule, "{$field} is over 256 code points");
        }
        if (!Text::wellFormed($value)) {
            throw new BrasilInterfaceApiException(ApiErrorKind::InvalidInput, $fn, "{$fn}: {$field} is not valid text", rule: $rule, field: $field);
        }
        $text = Text::trimmed($value);
        if ($text === '') {
            throw BrasilInterfaceApiException::badArgument($fn, $field, $rule, "{$field} is empty");
        }

        return $text;
    }

    private static function odataLiteral(string $value): string
    {
        return \rawurlencode(\str_replace("'", "''", $value));
    }

    private static function wholeOf(string $fn, Item $row, string $key): int
    {
        $posText = $row->decimal($key);
        if (!\ctype_digit($posText) || (float) $posText > 9007199254740991.0) {
            throw Http::upstream($fn, 'the reply has an unknown shape');
        }

        return (int) $posText;
    }

    private static function homeLoanRateOf(mixed $value, string $numberKey): HomeLoanRate
    {
        if (!$value instanceof \stdClass) {
            throw Http::upstream(self::FN_HOME, 'the reply has an unknown shape');
        }
        $row = new Item(self::FN_HOME, $value, $numberKey);

        return new HomeLoanRate(
            yearMonth: $row->text('anoMes'),
            monthLabel: $row->text('Mes'),
            modality: $row->text('Modalidade'),
            position: self::wholeOf(self::FN_HOME, $row, 'Posicao'),
            institution: $row->text('InstituicaoFinanceira'),
            cnpj8: $row->text('cnpj8'),
            ratePerMonth: $row->decimal('TaxaJurosAoMes'),
            ratePerYear: $row->decimal('TaxaJurosAoAno'),
        );
    }

    private static function dailyRateOf(mixed $value, string $numberKey): DailyRate
    {
        if (!$value instanceof \stdClass) {
            throw Http::upstream(self::FN_DAILY, 'the reply has an unknown shape');
        }
        $row = new Item(self::FN_DAILY, $value, $numberKey);

        return new DailyRate(
            startDate: $row->text('InicioPeriodo'),
            endDate: $row->text('FimPeriodo'),
            segment: $row->text('Segmento'),
            modality: $row->text('Modalidade'),
            position: self::wholeOf(self::FN_DAILY, $row, 'Posicao'),
            institution: $row->text('InstituicaoFinanceira'),
            cnpj8: $row->text('cnpj8'),
            ratePerMonth: $row->decimal('TaxaJurosAoMes'),
            ratePerYear: $row->decimal('TaxaJurosAoAno'),
        );
    }
}
