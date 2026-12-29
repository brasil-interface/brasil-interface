<?php

declare(strict_types=1);

namespace BrasilInterface\Tests;

use BrasilInterface\BrasilInterfaceException;
use BrasilInterface\ErrorKind;
use BrasilInterface\PixAutomatic;
use BrasilInterface\RecurrenceInput;
use BrasilInterface\RecurringChargeInput;
use PHPUnit\Framework\TestCase;

final class PixAutomaticTest extends TestCase
{
    private const ID = 'RR1234567820240115abcdefghijk';

    public function testARecurrenceIsJsonThatReadsBack(): void
    {
        $body = PixAutomatic::buildRecurrence(new RecurrenceInput(
            contract: '63100862',
            payerTaxId: '123.456.789-09',
            payerName: 'Fulano de Tal',
            startDate: '2024-04-01',
            frequency: 'MENSAL',
            retryPolicy: 'NAO_PERMITE',
            minimumAmount: '50',
        ));

        self::assertSame(
            [
                'vinculo' => ['contrato' => '63100862', 'devedor' => ['cpf' => '12345678909', 'nome' => 'Fulano de Tal']],
                'calendario' => ['dataInicial' => '2024-04-01', 'periodicidade' => 'MENSAL'],
                'valor' => ['valorMinimoRecebedor' => '50.00'],
                'politicaRetentativa' => 'NAO_PERMITE',
            ],
            \json_decode($body, true, flags: \JSON_THROW_ON_ERROR),
        );
    }

    public function testTheIdOfARecurrenceIsTrimmedInACharge(): void
    {
        $body = PixAutomatic::buildCharge(new RecurringChargeInput(
            recurrenceId: ' ' . self::ID . ' ',
            amount: '106.07',
            dueDate: '2024-04-15',
            account: '012682',
            accountType: 'CORRENTE',
        ));

        $json = \json_decode($body, true, flags: \JSON_THROW_ON_ERROR);
        self::assertIsArray($json);
        self::assertSame([self::ID, true], [$json['idRec'], $json['ajusteDiaUtil']]);
        self::assertSame('2024-01-15', PixAutomatic::getRecurrenceInfo(' ' . self::ID . ' ')->createdOn);
    }

    public function testTextThatIsNotUtf8IsNotText(): void
    {
        try {
            PixAutomatic::buildRecurrence(new RecurrenceInput(
                contract: '63100862',
                payerTaxId: '12345678909',
                payerName: "\xC3\x28",
                startDate: '2024-04-01',
                frequency: 'MENSAL',
                retryPolicy: 'NAO_PERMITE',
            ));
            self::fail('no error');
        } catch (BrasilInterfaceException $e) {
            self::assertSame(
                [ErrorKind::InvalidArgument, 'pixAutomatic.R3', 'payerName'],
                [$e->kind, $e->rule, $e->field],
            );
        }
    }

    public function testABodyThatIsNotUtf8IsInvalidInput(): void
    {
        try {
            PixAutomatic::getRecurrences("{\"recs\":[],\"x\":\"\xff\"}");
            self::fail('no error');
        } catch (BrasilInterfaceException $e) {
            self::assertSame([ErrorKind::InvalidInput, 'pixAutomatic.R14'], [$e->kind, $e->rule]);
        }
    }

    public function testARejectionSaysWhy(): void
    {
        $encerramento = ['rejeicao' => ['codigo' => 'AP13', 'descricao' => 'Rejeitada pelo pagador']];
        $body = \json_encode(['recs' => [['idRec' => self::ID, 'status' => 'REJEITADA', 'encerramento' => $encerramento]]], \JSON_THROW_ON_ERROR);

        self::assertEquals(
            [['recurrenceId' => self::ID, 'status' => 'REJEITADA', 'reasonCode' => 'AP13', 'reason' => 'Rejeitada pelo pagador']],
            array_map(
                static fn($r): array => ['recurrenceId' => $r->recurrenceId, 'status' => $r->status, 'reasonCode' => $r->reasonCode, 'reason' => $r->reason],
                PixAutomatic::getRecurrences($body),
            ),
        );
    }
}
