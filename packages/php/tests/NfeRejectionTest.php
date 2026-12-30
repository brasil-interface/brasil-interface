<?php

declare(strict_types=1);

namespace BrasilInterface\Tests;

use BrasilInterface\NfeRejection;
use BrasilInterface\NfeRejectionInfo;
use PHPUnit\Framework\TestCase;

final class NfeRejectionTest extends TestCase
{
    public function testIsValidAcceptsThreeOrFourDigitsWithSpacesAtAnyPlaceAndAtTheEnds(): void
    {
        self::assertTrue(NfeRejection::isValid('100'));
        self::assertTrue(NfeRejection::isValid('204'));
        self::assertTrue(NfeRejection::isValid('301'));
        self::assertTrue(NfeRejection::isValid('1000'));
        self::assertTrue(NfeRejection::isValid('1368'));
        self::assertTrue(NfeRejection::isValid(' 204 '));
        self::assertTrue(NfeRejection::isValid('2 04'));
        self::assertTrue(NfeRejection::isValid(' 10 00 '));
    }

    public function testIsValidRejectsACodeNotInTheTableAWrongLengthAndNonAsciiDigits(): void
    {
        self::assertFalse(NfeRejection::isValid('000'));
        self::assertFalse(NfeRejection::isValid('20'));
        self::assertFalse(NfeRejection::isValid('2040'));
        self::assertFalse(NfeRejection::isValid('20400'));
        self::assertFalse(NfeRejection::isValid('20A'));
        self::assertFalse(NfeRejection::isValid(''));
        self::assertFalse(NfeRejection::isValid('２０４'));
    }

    public function testGetReturnsTheRecordAndNullForAnUnknownCode(): void
    {
        self::assertEquals(
            new NfeRejectionInfo('100', 'processing', 'Autorizado o uso da NF-e', null),
            NfeRejection::get('100'),
        );
        self::assertEquals(
            new NfeRejectionInfo(
                '204',
                'rejected',
                'Rejeição: Duplicidade de NF-e [nRec:999999999999999]',
                'Consulte a chave de acesso na SEFAZ; esta numeração e série já foi autorizada anteriormente.',
            ),
            NfeRejection::get(' 204 '),
        );
        self::assertEquals(
            new NfeRejectionInfo(
                '301',
                'denied',
                'Uso Denegado: Irregularidade fiscal do emitente',
                'Regularize a situação cadastral do emitente junto à SEFAZ da UF antes de emitir novas notas.',
            ),
            NfeRejection::get('301'),
        );
        self::assertEquals(
            new NfeRejectionInfo(
                '1000',
                'rejected',
                'Município do fato gerador do IBS informado indevidamente',
                null,
            ),
            NfeRejection::get('1000'),
        );
        self::assertEquals(
            new NfeRejectionInfo(
                '1368',
                'rejected',
                'Código de Crédito Presumido (cCredPres) da Operação não permitido [nItem: 999]',
                null,
            ),
            NfeRejection::get('1368'),
        );
        self::assertNull(NfeRejection::get('000'));
        self::assertNull(NfeRejection::get(''));
    }
}
