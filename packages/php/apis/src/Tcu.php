<?php

declare(strict_types=1);

namespace BrasilInterface\Apis;

use BrasilInterface\Apis\Internal\Http;
use BrasilInterface\Apis\Internal\Isodate;
use BrasilInterface\Apis\Internal\Item;

/** TCU Open Data: public rulings and debarred legal entities (tcu.R1 to R9). */
final class Tcu
{
    private const RULINGS_BASE = 'https://dados-abertos.apps.tcu.gov.br';
    private const RULINGS_PATH = '/api/acordao/recupera-acordaos';
    private const DEBARRED_BASE = 'https://certidoes.apps.tcu.gov.br';
    private const DEBARRED_PATH = '/api/publico/responsaveis-inidoneos';
    private const MAX_OFFSET = 9007199254740991;
    private const MAX_LIMIT = 100;

    /**
     * List public TCU rulings with offset and limit pagination (tcu.R1 to R5, R9).
     *
     * @return list<Ruling>
     */
    public static function listRulings(
        mixed $offset,
        mixed $limit,
        ?string $baseUrl = null,
        int|float $timeout = 10,
        ?string $userAgent = null,
    ): array {
        $fn = 'tcu.listRulings';
        $client = Http::client($fn, self::RULINGS_BASE, $baseUrl, $timeout, $userAgent);
        if (!\is_int($offset)) {
            throw new BrasilInterfaceApiException(ApiErrorKind::InvalidInput, $fn, "{$fn}: offset must be an integer", rule: 'tcu.R1', field: 'offset');
        }
        if ($offset < 0 || $offset > self::MAX_OFFSET) {
            throw BrasilInterfaceApiException::badArgument($fn, 'offset', 'tcu.R1', 'offset out of range');
        }
        if (!\is_int($limit)) {
            throw new BrasilInterfaceApiException(ApiErrorKind::InvalidInput, $fn, "{$fn}: limit must be an integer", rule: 'tcu.R2', field: 'limit');
        }
        if ($limit < 1 || $limit > self::MAX_LIMIT) {
            throw BrasilInterfaceApiException::badArgument($fn, 'limit', 'tcu.R2', 'limit must be between 1 and 100');
        }
        $body = Http::getJson($client, self::RULINGS_PATH . "?inicio={$offset}&quantidade={$limit}", null, false, 'tcu.R5');
        if (!\is_array($body)) {
            throw Http::upstream($fn, 'the reply has an unknown shape');
        }

        return \array_values(\array_map(static fn(mixed $row): Ruling => self::rulingOf($fn, $row), $body));
    }

    /**
     * List debarred legal entities (CNPJ) sanctioned by TCU via POST (tcu.R6 to R8).
     *
     * @return list<DebarredCompany>
     */
    public static function listDebarredCompanies(
        ?string $baseUrl = null,
        int|float $timeout = 10,
        ?string $userAgent = null,
    ): array {
        $fn = 'tcu.listDebarredCompanies';
        $client = Http::client($fn, self::DEBARRED_BASE, $baseUrl, $timeout, $userAgent);
        $reply = Http::post($client, self::DEBARRED_PATH, '{}');
        if ($reply->status === 404) {
            throw new BrasilInterfaceApiException(ApiErrorKind::NotFound, $fn, "{$fn}: HTTP 404", rule: 'tcu.R8');
        }
        $body = \json_decode($reply->body);
        if (!\is_array($body)) {
            throw Http::upstream($fn, 'the reply has an unknown shape');
        }
        $out = [];
        foreach ($body as $raw) {
            if (!$raw instanceof \stdClass) {
                throw Http::upstream($fn, 'the reply has an unknown shape');
            }
            $row = new Item($fn, $raw);
            if ($row->text('tipoRegistro') === 'CNPJ') {
                $out[] = self::debarredOf($fn, $raw, $row);
            }
        }

        return $out;
    }

    private static function brDate(string $fn, Item $row, string $field): string
    {
        $raw = $row->text($field);
        if (\preg_match('/^([0-9]{2})\/([0-9]{2})\/([0-9]{4})\z/', $raw, $m) !== 1) {
            throw Http::upstream($fn, 'the reply has an unknown shape');
        }
        $iso = "{$m[3]}-{$m[2]}-{$m[1]}";
        if (Isodate::parseDay($iso) === null) {
            throw Http::upstream($fn, 'the reply has an unknown shape');
        }

        return $iso;
    }

    private static function optText(string $fn, \stdClass $raw, Item $row, string $field): ?string
    {
        if (!\property_exists($raw, $field)) {
            throw Http::upstream($fn, 'the reply has an unknown shape');
        }

        return $raw->{$field} === null ? null : $row->text($field);
    }

    private static function rulingOf(string $fn, mixed $raw): Ruling
    {
        if (!$raw instanceof \stdClass) {
            throw Http::upstream($fn, 'the reply has an unknown shape');
        }
        $row = new Item($fn, $raw);

        return new Ruling(
            key: $row->text('key'),
            type: $row->text('tipo'),
            year: $row->text('anoAcordao'),
            title: $row->text('titulo'),
            number: $row->text('numeroAcordao'),
            minutesNumber: self::optText($fn, $raw, $row, 'numeroAta'),
            panel: $row->text('colegiado'),
            sessionDate: self::brDate($fn, $row, 'dataSessao'),
            rapporteur: $row->text('relator'),
            status: $row->text('situacao'),
            summary: self::optText($fn, $raw, $row, 'sumario'),
            file: self::optText($fn, $raw, $row, 'urlArquivo'),
            pdf: self::optText($fn, $raw, $row, 'urlArquivoPdf'),
            link: self::optText($fn, $raw, $row, 'urlAcordao'),
        );
    }

    private static function debarredOf(string $fn, \stdClass $raw, Item $row): DebarredCompany
    {
        return new DebarredCompany(
            caseNumber: $row->text('numeroProcessoFormatado'),
            name: $row->text('nome'),
            cnpj: self::optText($fn, $raw, $row, 'numeroRegistro'),
            municipality: self::optText($fn, $raw, $row, 'municipio'),
            state: self::optText($fn, $raw, $row, 'uf'),
            rulingNumber: $row->text('numeroAcordaoFormatado'),
            rulingDate: self::brDate($fn, $row, 'dataAcordao'),
            finalJudgmentDate: self::brDate($fn, $row, 'dataTransitoEmJulgado'),
            sanctionEndDate: self::brDate($fn, $row, 'dataFinalSancao'),
            deliberations: $row->text('linkDeliberacoesProcesso'),
            tracking: $row->text('linkAcompanhamentoProcesso'),
        );
    }
}
