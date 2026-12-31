<?php

declare(strict_types=1);

namespace BrasilInterface\Apis;

use BrasilInterface\Apis\Internal\Http;
use BrasilInterface\Apis\Internal\Item;
use BrasilInterface\Apis\Internal\Text;

/** TransfereGov special transfer action plans without bank data (transferegov.R1 to R8). */
final class Transferegov
{
    private const BASE_URL = 'https://api.transferegov.gestao.gov.br';
    private const PATH = '/transferenciasespeciais/plano_acao_especial';
    private const PAGE_SIZE = 100;
    private const YEAR_MIN = 2020;
    private const YEAR_MAX = 9999;
    private const PAGE_MAX = 1000000;
    private const SELECT = 'id_plano_acao,codigo_plano_acao,ano_plano_acao,modalidade_plano_acao,'
        . 'situacao_plano_acao,cnpj_beneficiario_plano_acao,nome_beneficiario_plano_acao,'
        . 'uf_beneficiario_plano_acao,nome_parlamentar_emenda_plano_acao,'
        . 'ano_emenda_parlamentar_plano_acao,codigo_parlamentar_emenda_plano_acao,'
        . 'sequencial_emenda_parlamentar_plano_acao,numero_emenda_parlamentar_plano_acao,'
        . 'codigo_emenda_parlamentar_formatado_plano_acao,'
        . 'codigo_descricao_areas_politicas_publicas_plano_acao,'
        . 'descricao_programacao_orcamentaria_plano_acao,motivo_impedimento_plano_acao,'
        . 'valor_custeio_plano_acao,valor_investimento_plano_acao,id_programa';

    /**
     * Lists special transfer action plans (*Emendas PIX*), excluding all bank, branch and account fields.
     *
     * @throws BrasilInterfaceApiException
     */
    public static function listActionPlans(
        ActionPlanQuery $query,
        ?string $baseUrl = null,
        int|float $timeout = 10,
        ?string $userAgent = null,
    ): ActionPlanPage {
        $fn = 'transferegov.listActionPlans';
        $client = Http::client($fn, self::BASE_URL, $baseUrl, $timeout, $userAgent);
        $year = $query->year === null ? null : self::checkRange($fn, 'year', $query->year, self::YEAR_MIN, self::YEAR_MAX);
        $cnpj = $query->beneficiaryCnpj === null ? null : self::normalizeCnpj($fn, $query->beneficiaryCnpj);
        $page = $query->page === null ? 1 : self::checkRange($fn, 'page', $query->page, 1, self::PAGE_MAX);

        $params = ['select=' . self::SELECT];
        if ($year !== null) {
            $params[] = "ano_plano_acao=eq.{$year}";
        }
        if ($cnpj !== null) {
            $params[] = "cnpj_beneficiario_plano_acao=eq.{$cnpj}";
        }
        $params[] = 'order=id_plano_acao.asc';
        $params[] = 'limit=' . (self::PAGE_SIZE + 1);
        $params[] = 'offset=' . (($page - 1) * self::PAGE_SIZE);

        $body = Http::getJson($client, self::PATH . '?' . \implode('&', $params), null, true, 'transferegov.R6');
        if (!\is_array($body)) {
            throw Http::upstream($fn, 'the reply has an unknown shape');
        }
        $rows = \array_values(\array_map(static fn(mixed $row): ActionPlan => self::rowOf($fn, $row, $client->numberKey), $body));
        $hasMore = \count($rows) > self::PAGE_SIZE;

        return new ActionPlanPage(
            items: $hasMore ? \array_slice($rows, 0, self::PAGE_SIZE) : $rows,
            hasMore: $hasMore,
        );
    }

    private static function checkRange(string $fn, string $field, int $value, int $min, int $max): int
    {
        if ($value < $min || $value > $max) {
            throw BrasilInterfaceApiException::badArgument($fn, $field, 'transferegov.R1', "{$field} must be between {$min} and {$max}");
        }

        return $value;
    }

    private static function normalizeCnpj(string $fn, string $value): string
    {
        if (!Text::wellFormed($value)) {
            throw BrasilInterfaceApiException::badArgument($fn, 'beneficiaryCnpj', 'transferegov.R1', 'beneficiaryCnpj is not valid text');
        }
        if (!Text::withinCap($value)) {
            throw BrasilInterfaceApiException::badArgument($fn, 'beneficiaryCnpj', 'transferegov.R1', 'beneficiaryCnpj is over 256 code points');
        }
        $cleaned = (string) \preg_replace('/[.\/\- ]/', '', Text::trimmed($value));
        if (\preg_match('/\A[0-9A-Za-z]{12}[0-9]{2}\z/', $cleaned) !== 1) {
            throw BrasilInterfaceApiException::badArgument($fn, 'beneficiaryCnpj', 'transferegov.R1', 'beneficiaryCnpj must be 14 alphanumeric characters ending in 2 digits');
        }

        return \strtoupper($cleaned);
    }

    private static function rowOf(string $fn, mixed $value, string $numberKey): ActionPlan
    {
        if (!$value instanceof \stdClass) {
            throw Http::upstream($fn, 'the reply has an unknown shape');
        }
        $row = new Item($fn, $value, $numberKey);

        return new ActionPlan(
            id: self::wholeOf($fn, $row, 'id_plano_acao'),
            code: $row->text('codigo_plano_acao'),
            year: self::wholeOf($fn, $row, 'ano_plano_acao'),
            modality: $row->text('modalidade_plano_acao'),
            status: $row->text('situacao_plano_acao'),
            beneficiaryCnpj: $row->text('cnpj_beneficiario_plano_acao'),
            beneficiaryName: $row->text('nome_beneficiario_plano_acao'),
            beneficiaryUf: $row->text('uf_beneficiario_plano_acao'),
            parliamentarianName: $row->text('nome_parlamentar_emenda_plano_acao'),
            amendmentYear: $row->text('ano_emenda_parlamentar_plano_acao'),
            parliamentarianCode: $row->text('codigo_parlamentar_emenda_plano_acao'),
            amendmentSequence: self::wholeOf($fn, $row, 'sequencial_emenda_parlamentar_plano_acao'),
            amendmentNumber: $row->text('numero_emenda_parlamentar_plano_acao'),
            amendmentFormattedCode: $row->text('codigo_emenda_parlamentar_formatado_plano_acao'),
            policyAreas: self::sentNull($fn, $value, 'codigo_descricao_areas_politicas_publicas_plano_acao') ? null : $row->text('codigo_descricao_areas_politicas_publicas_plano_acao'),
            budgetDescription: self::sentNull($fn, $value, 'descricao_programacao_orcamentaria_plano_acao') ? null : $row->text('descricao_programacao_orcamentaria_plano_acao'),
            impedimentReason: self::sentNull($fn, $value, 'motivo_impedimento_plano_acao') ? null : $row->text('motivo_impedimento_plano_acao'),
            currentExpenseAmount: $row->decimal('valor_custeio_plano_acao'),
            investmentAmount: $row->decimal('valor_investimento_plano_acao'),
            programId: self::wholeOf($fn, $row, 'id_programa'),
        );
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
}
