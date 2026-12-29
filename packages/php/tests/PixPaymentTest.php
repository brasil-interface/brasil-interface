<?php

declare(strict_types=1);

namespace BrasilInterface\Tests;

use BrasilInterface\BrasilInterfaceException;
use BrasilInterface\ErrorKind;
use BrasilInterface\ImmediateChargeInput;
use BrasilInterface\PixCharge;
use BrasilInterface\PixPayment;
use BrasilInterface\RefundInput;
use PHPUnit\Framework\TestCase;

final class PixPaymentTest extends TestCase
{
    private const PIX = [
        'endToEndId' => 'E12345678202009091221abcdef12345',
        'valor' => '110.00',
        'horario' => '2020-09-09T20:15:00.358Z',
    ];

    public function testARefundIsJsonThatReadsBack(): void
    {
        $description = 'Troco "devolvido" \\';
        $body = PixPayment::buildRefund(new RefundInput(amount: '7.9', description: $description));

        self::assertSame(
            ['valor' => '7.90', 'descricao' => $description],
            \json_decode($body, true, flags: \JSON_THROW_ON_ERROR),
        );
    }

    public function testAPaymentAndItsRefundsComeFromTheSameBody(): void
    {
        $refund = [
            'id' => '1',
            'rtrId' => 'D12345678202009091221abcdf098765',
            'valor' => '10.00',
            'horario' => ['solicitacao' => self::PIX['horario']],
            'status' => 'EM_PROCESSAMENTO',
        ];
        $body = \json_encode(['pix' => [self::PIX, self::PIX + ['devolucoes' => [$refund]]]], \JSON_THROW_ON_ERROR);

        self::assertCount(2, PixPayment::getPayments($body));
        self::assertEquals(
            [[self::PIX['endToEndId'], '1', 'ORIGINAL', null]],
            array_map(
                static fn($r): array => [$r->endToEndId, $r->refundId, $r->nature, $r->settledAt],
                PixPayment::getRefunds($body),
            ),
        );
    }

    public function testTheBodyOfAChargeThatWasBuiltIsNotANotification(): void
    {
        $body = PixCharge::buildImmediate(new ImmediateChargeInput(receiver: 'cobranca@example.com', amount: '1.00'));

        try {
            PixPayment::getPayments($body);
            self::fail('no error');
        } catch (BrasilInterfaceException $e) {
            self::assertSame([ErrorKind::InvalidInput, 'pixPayment.R6'], [$e->kind, $e->rule]);
        }
    }

    public function testABodyHasUpTo1000000CodePoints(): void
    {
        $start = '{"pix":[],"x":"';
        $body = $start . \str_repeat("\u{1F600}", 1000000 - \strlen($start) - 2) . '"}';
        self::assertSame([], PixPayment::getPayments($body));

        try {
            PixPayment::getPayments($body . ' ');
            self::fail('no error');
        } catch (BrasilInterfaceException $e) {
            self::assertSame([ErrorKind::InvalidInput, 'pixPayment.R5'], [$e->kind, $e->rule]);
        }
    }

    public function testTextThatIsNotUtf8IsNotText(): void
    {
        try {
            PixPayment::buildRefund(new RefundInput(amount: '7.90', description: "\xC3\x28"));
            self::fail('no error');
        } catch (BrasilInterfaceException $e) {
            self::assertSame(
                [ErrorKind::InvalidArgument, 'pixPayment.R1', 'description'],
                [$e->kind, $e->rule, $e->field],
            );
        }
    }

    public function testABodyThatIsNotUtf8IsInvalidInput(): void
    {
        try {
            PixPayment::getRefunds("{\"pix\":[],\"x\":\"\xff\"}");
            self::fail('no error');
        } catch (BrasilInterfaceException $e) {
            self::assertSame([ErrorKind::InvalidInput, 'pixPayment.R5'], [$e->kind, $e->rule]);
        }
    }
}
