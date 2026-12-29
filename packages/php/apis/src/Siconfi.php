<?php

declare(strict_types=1);

namespace BrasilInterface\Apis;

use BrasilInterface\Apis\Internal\Http;
use BrasilInterface\Apis\Internal\Item;
use BrasilInterface\Apis\Internal\Text;

/** Tesouro Nacional SICONFI ORDS client: entes, RREO, RGF and DCA (siconfi.R1 to R10). */
final class Siconfi
{
    private const BASE_URL = 'https://apidatalake.tesouro.gov.br';
    private const PREFIX = '/ords/siconfi/tt';
    private const MAX_PAGES = 20;
    private const YEAR_MIN = 1;
    private const YEAR_MAX = 9999;
    private const ENTITY_MIN = 1;
    private const ENTITY_MAX = 9_999_999;
    private const POWERS = ['E', 'L', 'J', 'M', 'D'];

    /**
     * @return list<SiconfiEntity>
     */
    public static function listEntities(
        ?string $baseUrl = null,
        int|float $timeout = 10,
        ?string $userAgent = null,
    ): array {
        $fn = 'siconfi.listEntities';
        $client = Http::client($fn, self::BASE_URL, $baseUrl, $timeout, $userAgent);
        $rows = self::fetchAll($client, self::PREFIX . '/entes');

        return \array_map(static fn(mixed $row): SiconfiEntity => self::entityOf($fn, $row, $client->numberKey), $rows);
    }

    /**
     * @return list<RreoEntry>
     */
    public static function getRreo(
        mixed $year,
        mixed $period,
        mixed $entityCode,
        StatementType $statementType = StatementType::Standard,
        ?string $annex = null,
        ?string $baseUrl = null,
        int|float $timeout = 10,
        ?string $userAgent = null,
    ): array {
        $fn = 'siconfi.getRreo';
        $client = Http::client($fn, self::BASE_URL, $baseUrl, $timeout, $userAgent);
        $cleanAnnex = self::annexOpt($fn, $annex);
        $y = self::wholeArg($fn, 'year', 'siconfi.R4', $year, self::YEAR_MIN, self::YEAR_MAX);
        $p = self::wholeArg($fn, 'period', 'siconfi.R4', $period, 1, 6);
        $e = self::wholeArg($fn, 'entityCode', 'siconfi.R4', $entityCode, self::ENTITY_MIN, self::ENTITY_MAX);
        $stmt = $statementType === StatementType::Simplified ? 'RREO Simplificado' : 'RREO';
        $path = self::PREFIX . "/rreo?an_exercicio={$y}&nr_periodo={$p}&co_tipo_demonstrativo=" . \rawurlencode($stmt) . "&id_ente={$e}";
        if ($cleanAnnex !== null) {
            $path .= '&no_anexo=' . \rawurlencode($cleanAnnex);
        }
        $rows = self::fetchAll($client, $path);

        return \array_map(static fn(mixed $row): RreoEntry => self::rreoOf($fn, $row, $client->numberKey), $rows);
    }

    /**
     * @return list<RgfEntry>
     */
    public static function getRgf(
        mixed $year,
        mixed $period,
        mixed $entityCode,
        string $power,
        Periodicity $periodicity = Periodicity::Quadrimestral,
        StatementType $statementType = StatementType::Standard,
        ?string $annex = null,
        ?string $baseUrl = null,
        int|float $timeout = 10,
        ?string $userAgent = null,
    ): array {
        $fn = 'siconfi.getRgf';
        $client = Http::client($fn, self::BASE_URL, $baseUrl, $timeout, $userAgent);
        $cleanAnnex = self::annexOpt($fn, $annex);
        $semestral = $periodicity === Periodicity::Semestral;
        $per = $semestral ? 'S' : 'Q';
        $pMax = $semestral ? 2 : 3;
        $stmt = $statementType === StatementType::Simplified ? 'RGF Simplificado' : 'RGF';
        $y = self::wholeArg($fn, 'year', 'siconfi.R5', $year, self::YEAR_MIN, self::YEAR_MAX);
        $p = self::wholeArg($fn, 'period', 'siconfi.R5', $period, 1, $pMax);
        $e = self::wholeArg($fn, 'entityCode', 'siconfi.R5', $entityCode, self::ENTITY_MIN, self::ENTITY_MAX);
        $pw = self::powerArg($fn, $power);
        $path = self::PREFIX . "/rgf?an_exercicio={$y}&in_periodicidade={$per}&nr_periodo={$p}&co_tipo_demonstrativo=" . \rawurlencode($stmt) . "&co_poder={$pw}&id_ente={$e}";
        if ($cleanAnnex !== null) {
            $path .= '&no_anexo=' . \rawurlencode($cleanAnnex);
        }
        $rows = self::fetchAll($client, $path);

        return \array_map(static fn(mixed $row): RgfEntry => self::rgfOf($fn, $row, $client->numberKey), $rows);
    }

    /**
     * @return list<DcaEntry>
     */
    public static function getDca(
        mixed $year,
        mixed $entityCode,
        ?string $annex = null,
        ?string $baseUrl = null,
        int|float $timeout = 10,
        ?string $userAgent = null,
    ): array {
        $fn = 'siconfi.getDca';
        $client = Http::client($fn, self::BASE_URL, $baseUrl, $timeout, $userAgent);
        $cleanAnnex = self::annexOpt($fn, $annex);
        $y = self::wholeArg($fn, 'year', 'siconfi.R6', $year, self::YEAR_MIN, self::YEAR_MAX);
        $e = self::wholeArg($fn, 'entityCode', 'siconfi.R6', $entityCode, self::ENTITY_MIN, self::ENTITY_MAX);
        $path = self::PREFIX . "/dca?an_exercicio={$y}&id_ente={$e}";
        if ($cleanAnnex !== null) {
            $path .= '&no_anexo=' . \rawurlencode($cleanAnnex);
        }
        $rows = self::fetchAll($client, $path);

        return \array_map(static fn(mixed $row): DcaEntry => self::dcaOf($fn, $row, $client->numberKey), $rows);
    }

    /**
     * @return list<mixed>
     */
    private static function fetchAll(\BrasilInterface\Apis\Internal\Client $client, string $path): array
    {
        $fn = $client->fn;
        $out = [];
        $offset = 0;
        $sep = \str_contains($path, '?') ? '&' : '?';
        for ($page = 0; $page < self::MAX_PAGES; $page++) {
            $pagePath = $offset === 0 ? $path : "{$path}{$sep}offset={$offset}";
            $body = Http::getJson($client, $pagePath, null, true, 'siconfi.R9');
            if (!$body instanceof \stdClass || !\property_exists($body, 'items') || !\property_exists($body, 'hasMore')) {
                throw new BrasilInterfaceApiException(ApiErrorKind::Upstream, $fn, "{$fn}: reply missing items or hasMore", rule: 'siconfi.R2');
            }
            if (!\is_array($body->items) || !\is_bool($body->hasMore)) {
                throw new BrasilInterfaceApiException(ApiErrorKind::Upstream, $fn, "{$fn}: reply missing items or hasMore", rule: 'siconfi.R2');
            }
            if ($body->hasMore && $body->items === []) {
                throw new BrasilInterfaceApiException(ApiErrorKind::Upstream, $fn, "{$fn}: empty page with hasMore=true", rule: 'siconfi.R2');
            }
            foreach ($body->items as $row) {
                $out[] = $row;
            }
            if (!$body->hasMore) {
                return $out;
            }
            $offset += \count($body->items);
        }

        throw new BrasilInterfaceApiException(ApiErrorKind::Upstream, $fn, "{$fn}: too many pages", rule: 'siconfi.R2');
    }

    private static function wholeArg(string $fn, string $field, string $rule, mixed $value, int $lo, int $hi): int
    {
        if (!\is_int($value)) {
            throw new BrasilInterfaceApiException(ApiErrorKind::InvalidInput, $fn, "{$fn}: {$field} must be an integer", rule: $rule, field: $field);
        }
        if ($value < $lo || $value > $hi) {
            throw BrasilInterfaceApiException::badArgument($fn, $field, $rule, "{$field} must be between {$lo} and {$hi}");
        }

        return $value;
    }

    private static function annexOpt(string $fn, ?string $value): ?string
    {
        if ($value === null) {
            return null;
        }
        if (!Text::withinCap($value)) {
            throw BrasilInterfaceApiException::badArgument($fn, 'annex', 'siconfi.R7', 'annex is over 256 code points');
        }
        if (!Text::wellFormed($value)) {
            throw BrasilInterfaceApiException::badArgument($fn, 'annex', 'siconfi.R7', 'annex must be valid text');
        }
        $text = Text::trimmed($value);
        if ($text === '') {
            throw BrasilInterfaceApiException::badArgument($fn, 'annex', 'siconfi.R7', 'annex is empty');
        }

        return $text;
    }

    private static function powerArg(string $fn, string $value): string
    {
        if (!Text::withinCap($value)) {
            throw BrasilInterfaceApiException::badArgument($fn, 'power', 'siconfi.R5', 'power is over 256 code points');
        }
        if (!Text::wellFormed($value)) {
            throw new BrasilInterfaceApiException(ApiErrorKind::InvalidInput, $fn, "{$fn}: power is not valid text", rule: 'siconfi.R5', field: 'power');
        }
        $text = \strtoupper(Text::trimmed($value));
        if (!\in_array($text, self::POWERS, true)) {
            throw BrasilInterfaceApiException::badArgument($fn, 'power', 'siconfi.R5', 'power must be E, L, J, M or D');
        }

        return $text;
    }

    private static function sentNull(string $fn, \stdClass $row, string $name): bool
    {
        if (!\property_exists($row, $name)) {
            throw Http::upstream($fn, 'the reply has an unknown shape');
        }

        return $row->{$name} === null;
    }

    private static function wholeOf(string $fn, Item $row, string $name): int
    {
        $text = $row->decimal($name);
        if (!\ctype_digit($text) || (float) $text > 9007199254740991.0) {
            throw Http::upstream($fn, 'the reply has an unknown shape');
        }

        return (int) $text;
    }

    private static function capitalOf(string $fn, string $raw): bool
    {
        $text = Text::trimmed($raw);
        if ($text === '1') {
            return true;
        }
        if ($text === '0') {
            return false;
        }

        throw new BrasilInterfaceApiException(ApiErrorKind::Upstream, $fn, "{$fn}: invalid capital flag", rule: 'siconfi.R3');
    }

    private static function entityOf(string $fn, mixed $value, string $numberKey): SiconfiEntity
    {
        if (!$value instanceof \stdClass) {
            throw Http::upstream($fn, 'the reply has an unknown shape');
        }
        $row = new Item($fn, $value, $numberKey);

        return new SiconfiEntity(
            ibgeCode: self::wholeOf($fn, $row, 'cod_ibge'),
            name: $row->text('ente'),
            isCapital: self::capitalOf($fn, $row->text('capital')),
            region: $row->text('regiao'),
            uf: self::sentNull($fn, $value, 'uf') ? null : $row->text('uf'),
            sphere: $row->text('esfera'),
            year: self::wholeOf($fn, $row, 'exercicio'),
            population: self::wholeOf($fn, $row, 'populacao'),
            cnpj: $row->text('cnpj'),
        );
    }

    private static function rreoOf(string $fn, mixed $value, string $numberKey): RreoEntry
    {
        if (!$value instanceof \stdClass) {
            throw Http::upstream($fn, 'the reply has an unknown shape');
        }
        $row = new Item($fn, $value, $numberKey);

        return new RreoEntry(
            year: self::wholeOf($fn, $row, 'exercicio'),
            statementType: $row->text('demonstrativo'),
            period: self::wholeOf($fn, $row, 'periodo'),
            periodicity: $row->text('periodicidade'),
            institution: $row->text('instituicao'),
            ibgeCode: self::wholeOf($fn, $row, 'cod_ibge'),
            uf: $row->text('uf'),
            population: self::wholeOf($fn, $row, 'populacao'),
            annex: $row->text('anexo'),
            sphere: $row->text('esfera'),
            label: $row->text('rotulo'),
            column: $row->text('coluna'),
            accountCode: $row->text('cod_conta'),
            account: $row->text('conta'),
            value: $row->decimal('valor'),
        );
    }

    private static function rgfOf(string $fn, mixed $value, string $numberKey): RgfEntry
    {
        if (!$value instanceof \stdClass) {
            throw Http::upstream($fn, 'the reply has an unknown shape');
        }
        $row = new Item($fn, $value, $numberKey);

        return new RgfEntry(
            year: self::wholeOf($fn, $row, 'exercicio'),
            period: self::wholeOf($fn, $row, 'periodo'),
            periodicity: $row->text('periodicidade'),
            institution: $row->text('instituicao'),
            ibgeCode: self::wholeOf($fn, $row, 'cod_ibge'),
            uf: $row->text('uf'),
            power: $row->text('co_poder'),
            population: self::wholeOf($fn, $row, 'populacao'),
            annex: $row->text('anexo'),
            sphere: $row->text('esfera'),
            label: $row->text('rotulo'),
            column: $row->text('coluna'),
            accountCode: $row->text('cod_conta'),
            account: $row->text('conta'),
            value: $row->decimal('valor'),
        );
    }

    private static function dcaOf(string $fn, mixed $value, string $numberKey): DcaEntry
    {
        if (!$value instanceof \stdClass) {
            throw Http::upstream($fn, 'the reply has an unknown shape');
        }
        $row = new Item($fn, $value, $numberKey);

        return new DcaEntry(
            year: self::wholeOf($fn, $row, 'exercicio'),
            institution: $row->text('instituicao'),
            ibgeCode: self::wholeOf($fn, $row, 'cod_ibge'),
            uf: $row->text('uf'),
            annex: $row->text('anexo'),
            label: $row->text('rotulo'),
            column: $row->text('coluna'),
            accountCode: $row->text('cod_conta'),
            account: $row->text('conta'),
            value: $row->decimal('valor'),
            population: self::wholeOf($fn, $row, 'populacao'),
        );
    }
}
