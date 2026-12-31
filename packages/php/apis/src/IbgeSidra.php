<?php

declare(strict_types=1);

namespace BrasilInterface\Apis;

use BrasilInterface\Apis\Internal\Http;
use BrasilInterface\Apis\Internal\Refusal;
use BrasilInterface\Apis\Internal\Text;

/** IBGE SIDRA aggregate tables client (ibgeSidra.R1 to R8). */
final class IbgeSidra
{
    private const FN = 'ibgeSidra.query';
    private const BASE_URL = 'https://apisidra.ibge.gov.br';
    private const MAX_CLASSIFICATIONS = 10;
    private const HEADER_NC = 'Nível Territorial (Código)';
    private const HEADER_V = 'Valor';
    private const DIGITS = '/^[0-9]+$/D';
    private const TERRITORY = '/^(?:all|[0-9]+(?:[,-][0-9]+)*)$/D';
    private const VARIABLE = '/^(?:all|allxp|[0-9]+(?:,[0-9]+)*)$/D';
    private const PERIOD = '/^(?:all|last|first|(?:last|first) [1-9][0-9]*|[0-9]+(?:[,-][0-9]+)*)$/D';
    private const DECIMAL = '/^-?[0-9]+(?:\.[0-9]+)?$/D';
    private const RANGE_CODE = '/^[A-WY-Z]$/D';
    private const MAX_INDEX_DIGITS = 18;
    private const DIM_NAME = '/^D0*([1-9][0-9]*|0)N$/D';
    private const SPECIAL_MARKS = [
        '-' => 'zero',
        '..' => 'not_applicable',
        '...' => 'not_available',
        'X' => 'suppressed',
    ];

    /**
     * Queries an IBGE SIDRA aggregate table. Live API enforces a limit of 100,000 values per request.
     *
     * @return list<SidraValue>
     */
    public static function query(
        SidraQuery $query,
        ?string $baseUrl = null,
        int|float $timeout = 10,
        ?string $userAgent = null,
    ): array {
        $client = Http::client(self::FN, self::BASE_URL, $baseUrl, $timeout, $userAgent);
        $table = self::checkText('table', $query->table, self::DIGITS);
        $level = self::checkText('territoryLevel', $query->territoryLevel, self::DIGITS);
        $territory = self::checkText('territory', $query->territory, self::TERRITORY);
        $variable = self::checkText('variable', $query->variable, self::VARIABLE);
        $period = self::checkText('period', $query->period, self::PERIOD);
        $filters = $query->classifications ?? [];
        if (\count($filters) > self::MAX_CLASSIFICATIONS) {
            throw BrasilInterfaceApiException::badArgument(self::FN, 'classifications', 'ibgeSidra.R2', 'classifications accepts at most 10 entries');
        }
        $encodedPeriod = \str_replace(' ', '%20', $period);
        $path = "/values/t/{$table}/n{$level}/{$territory}/v/{$variable}/p/{$encodedPeriod}";
        foreach ($filters as $filter) {
            $cid = self::checkText('id', $filter->id, self::DIGITS);
            $cats = self::checkText('categories', $filter->categories, self::TERRITORY);
            $path .= "/c{$cid}/{$cats}";
        }
        $body = Http::getJson($client, $path, new Refusal('query', 'ibgeSidra.R6'), false, 'ibgeSidra.R6');
        return self::parseBody($body);
    }

    private static function checkText(string $field, string $value, string $pattern): string
    {
        if (!Text::wellFormed($value)) {
            throw BrasilInterfaceApiException::badArgument(self::FN, $field, 'ibgeSidra.R1', "{$field} must be valid text");
        }
        if (!Text::withinCap($value)) {
            throw BrasilInterfaceApiException::badArgument(self::FN, $field, 'ibgeSidra.R1', "{$field} is over 256 code points");
        }
        $text = Text::trimmed($value);
        if ($text === '') {
            throw BrasilInterfaceApiException::badArgument(self::FN, $field, 'ibgeSidra.R1', "{$field} is empty");
        }
        if (\preg_match($pattern, $text) !== 1) {
            throw BrasilInterfaceApiException::badArgument(self::FN, $field, 'ibgeSidra.R2', "{$field} has an invalid SIDRA value");
        }
        return $text;
    }

    private static function reqStr(\stdClass $row, string $key): string
    {
        $value = $row->{$key} ?? null;
        if (!\is_string($value)) {
            throw Http::upstream(self::FN, 'missing or invalid SIDRA field');
        }
        return $value;
    }

    private static function optStr(\stdClass $row, string $key): ?string
    {
        if (!\property_exists($row, $key) || $row->{$key} === null) {
            return null;
        }
        $value = $row->{$key};
        if (!\is_string($value)) {
            throw Http::upstream(self::FN, 'invalid optional SIDRA field');
        }
        return $value === '' ? null : $value;
    }

    /** @return list<array{0: int, 1: string}> */
    private static function classificationSlots(\stdClass $header): array
    {
        $slots = [];
        foreach (\get_object_vars($header) as $key => $value) {
            if (\preg_match(self::DIM_NAME, (string) $key, $m) !== 1) {
                continue;
            }
            // An index over the range is the largest one, which no row has.
            $index = \strlen($m[1]) > self::MAX_INDEX_DIGITS ? \PHP_INT_MAX : (int) $m[1];
            if ($index < 4) {
                continue;
            }
            if (!\is_string($value)) {
                throw Http::upstream(self::FN, 'invalid classification header');
            }
            $slots[] = [$index, $value];
        }
        \usort($slots, static fn(array $a, array $b): int => $a[0] <=> $b[0]);
        return $slots;
    }

    /** @return list<SidraValue> */
    private static function parseBody(mixed $body): array
    {
        if (!\is_array($body) || $body === []) {
            throw Http::upstream(self::FN, 'reply must be a non-empty array');
        }
        $header = $body[0];
        if (!$header instanceof \stdClass || ($header->NC ?? null) !== self::HEADER_NC || ($header->V ?? null) !== self::HEADER_V) {
            throw Http::upstream(self::FN, 'invalid SIDRA header row');
        }
        $slots = self::classificationSlots($header);
        $out = [];
        for ($i = 1, $n = \count($body); $i < $n; $i++) {
            $row = $body[$i];
            if (!$row instanceof \stdClass) {
                throw Http::upstream(self::FN, 'SIDRA row must be an object');
            }
            $rawV = self::reqStr($row, 'V');
            if (isset(self::SPECIAL_MARKS[$rawV])) {
                $value = null;
                $status = self::SPECIAL_MARKS[$rawV];
                $rangeCode = null;
            } elseif (\preg_match(self::RANGE_CODE, $rawV) === 1) {
                $value = null;
                $status = 'range';
                $rangeCode = $rawV;
            } elseif (\preg_match(self::DECIMAL, $rawV) === 1) {
                $value = $rawV;
                $status = null;
                $rangeCode = null;
            } else {
                throw Http::upstream(self::FN, 'invalid SIDRA value');
            }
            $classifications = [];
            foreach ($slots as [$idx, $label]) {
                $classifications[] = new SidraCategory(
                    classification: $label,
                    code: self::reqStr($row, "D{$idx}C"),
                    name: self::reqStr($row, "D{$idx}N"),
                );
            }
            $out[] = new SidraValue(
                levelCode: self::reqStr($row, 'NC'),
                levelName: self::reqStr($row, 'NN'),
                territoryCode: self::reqStr($row, 'D1C'),
                territoryName: self::reqStr($row, 'D1N'),
                variableCode: self::reqStr($row, 'D2C'),
                variableName: self::reqStr($row, 'D2N'),
                periodCode: self::reqStr($row, 'D3C'),
                periodName: self::reqStr($row, 'D3N'),
                unitCode: self::optStr($row, 'MC'),
                unitName: self::optStr($row, 'MN'),
                classifications: $classifications,
                value: $value,
                status: $status,
                rangeCode: $rangeCode,
            );
        }
        return $out;
    }
}
