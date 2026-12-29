<?php

declare(strict_types=1);

namespace BrasilInterface\Apis;

use BrasilInterface\Apis\Internal\Http;
use BrasilInterface\Apis\Internal\Isodate;

/** Senado Federal Open Data API client (senado.R1 to R10). */
final class Senado
{
    private const BASE_URL = 'https://legis.senado.leg.br';
    private const MAX_CODE = 9007199254740991;

    /**
     * List senators currently in office (senado.R2, senado.R5).
     *
     * @return list<Senator>
     */
    public static function listSenators(
        ?string $baseUrl = null,
        int|float $timeout = 10,
        ?string $userAgent = null,
    ): array {
        $fn = 'senado.listSenators';
        $client = Http::client($fn, self::BASE_URL, $baseUrl, $timeout, $userAgent);
        $body = self::obj($fn, Http::getJson($client, '/dadosabertos/senador/lista/atual.json', null, false, 'senado.R8'));
        $root = self::obj($fn, $body->ListaParlamentarEmExercicio ?? null);
        $ps = self::obj($fn, $root->Parlamentares ?? null);
        $list = $ps->Parlamentar ?? null;
        if (!\is_array($list)) {
            throw Http::upstream($fn, 'the reply has an unknown shape');
        }

        return \array_values(\array_map(static fn(mixed $item): Senator => self::senatorOf($fn, $item), $list));
    }

    /**
     * Look up a senator by numeric code; returns null when absent on HTTP 200 (DEC-511).
     */
    public static function getSenator(
        mixed $code,
        ?string $baseUrl = null,
        int|float $timeout = 10,
        ?string $userAgent = null,
    ): ?Senator {
        $fn = 'senado.getSenator';
        $client = Http::client($fn, self::BASE_URL, $baseUrl, $timeout, $userAgent);
        $id = self::codeOf($fn, $code);
        $body = self::obj($fn, Http::getJson($client, "/dadosabertos/senador/{$id}.json", null, false, 'senado.R8'));
        $det = self::obj($fn, $body->DetalheParlamentar ?? null);
        $parl = \property_exists($det, 'Parlamentar') ? $det->Parlamentar : null;

        return $parl === null ? null : self::senatorOf($fn, $parl);
    }

    /**
     * Look up a legislative matter by numeric code; returns null when absent on HTTP 200 (DEC-511).
     */
    public static function getMatter(
        mixed $code,
        ?string $baseUrl = null,
        int|float $timeout = 10,
        ?string $userAgent = null,
    ): ?Matter {
        $fn = 'senado.getMatter';
        $client = Http::client($fn, self::BASE_URL, $baseUrl, $timeout, $userAgent);
        $id = self::codeOf($fn, $code);
        $body = self::obj($fn, Http::getJson($client, "/dadosabertos/materia/{$id}.json", null, false, 'senado.R8'));
        $det = self::obj($fn, $body->DetalheMateria ?? null);
        $mat = \property_exists($det, 'Materia') ? $det->Materia : null;

        return $mat === null ? null : self::matterOf($fn, $mat);
    }

    private static function codeOf(string $fn, mixed $code): int
    {
        if (!\is_int($code) || $code < 1 || $code > self::MAX_CODE) {
            throw BrasilInterfaceApiException::badArgument($fn, 'code', 'senado.R1', 'code must be an integer from 1 to 2^53 - 1');
        }

        return $code;
    }

    private static function obj(string $fn, mixed $value): \stdClass
    {
        if (!$value instanceof \stdClass) {
            throw Http::upstream($fn, 'the reply has an unknown shape');
        }

        return $value;
    }

    private static function reqStr(string $fn, \stdClass $obj, string $key): string
    {
        if (!\property_exists($obj, $key) || !\is_string($obj->{$key})) {
            throw Http::upstream($fn, 'the reply has an unknown shape');
        }

        return $obj->{$key};
    }

    private static function optStr(string $fn, ?\stdClass $obj, string $key): ?string
    {
        if ($obj === null || !\property_exists($obj, $key) || $obj->{$key} === null) {
            return null;
        }
        if (!\is_string($obj->{$key})) {
            throw Http::upstream($fn, 'the reply has an unknown shape');
        }

        return $obj->{$key};
    }

    private static function optDate(string $fn, ?\stdClass $obj, string $key): ?string
    {
        $value = self::optStr($fn, $obj, $key);
        if ($value !== null && Isodate::parseDay($value) === null) {
            throw Http::upstream($fn, 'the reply has an unknown shape');
        }

        return $value;
    }

    private static function senatorOf(string $fn, mixed $holder): Senator
    {
        $ip = self::obj($fn, self::obj($fn, $holder)->IdentificacaoParlamentar ?? null);

        return new Senator(
            code: self::reqStr($fn, $ip, 'CodigoParlamentar'),
            name: self::reqStr($fn, $ip, 'NomeParlamentar'),
            fullName: self::reqStr($fn, $ip, 'NomeCompletoParlamentar'),
            gender: self::reqStr($fn, $ip, 'SexoParlamentar'),
            party: self::optStr($fn, $ip, 'SiglaPartidoParlamentar'),
            uf: self::reqStr($fn, $ip, 'UfParlamentar'),
            photoUrl: self::optStr($fn, $ip, 'UrlFotoParlamentar'),
            pageUrl: self::optStr($fn, $ip, 'UrlPaginaParlamentar'),
            email: self::optStr($fn, $ip, 'EmailParlamentar'),
        );
    }

    private static function matterOf(string $fn, mixed $raw): Matter
    {
        $m = self::obj($fn, $raw);
        $im = self::obj($fn, $m->IdentificacaoMateria ?? null);
        $dbRaw = \property_exists($m, 'DadosBasicosMateria') ? $m->DadosBasicosMateria : null;
        $db = $dbRaw === null ? null : self::obj($fn, $dbRaw);
        $tram = self::reqStr($fn, $im, 'IndicadorTramitando');
        $inProgress = match ($tram) {
            'Sim' => true,
            'Não' => false,
            default => throw Http::upstream($fn, 'the reply has an unknown shape'),
        };

        return new Matter(
            code: self::reqStr($fn, $im, 'CodigoMateria'),
            identification: self::reqStr($fn, $im, 'DescricaoIdentificacaoMateria'),
            subtype: self::reqStr($fn, $im, 'SiglaSubtipoMateria'),
            subtypeDescription: self::reqStr($fn, $im, 'DescricaoSubtipoMateria'),
            number: self::reqStr($fn, $im, 'NumeroMateria'),
            year: self::reqStr($fn, $im, 'AnoMateria'),
            inProgress: $inProgress,
            summary: self::optStr($fn, $db, 'EmentaMateria'),
            author: self::optStr($fn, $db, 'Autor'),
            presentedOn: self::optDate($fn, $db, 'DataApresentacao'),
        );
    }
}
