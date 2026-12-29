<?php

declare(strict_types=1);

namespace BrasilInterface\Tests;

use BrasilInterface\BrasilInterfaceException;
use BrasilInterface\DocumentMatch;
use BrasilInterface\DocumentScan;
use BrasilInterface\ErrorKind;
use PHPUnit\Framework\Attributes\Group;
use PHPUnit\Framework\Attributes\RunInSeparateProcess;
use PHPUnit\Framework\TestCase;

final class DocumentScanTest extends TestCase
{
    private const CPF = '17286809725';
    private const CNPJ = '12.abc.345/01de-35';
    private const MAX = 1_000_000;

    public function testFindsEachDocumentWithItsPositionInCodePoints(): void
    {
        self::assertEquals([
            new DocumentMatch('cpf', self::CPF, 2, 13),
            new DocumentMatch('cnpj', '12ABC34501DE35', 16, 34),
        ], DocumentScan::find("😀 " . self::CPF . ", 😀" . self::CNPJ));
    }

    public function testMasksEachDocumentAndKeepsTheRest(): void
    {
        self::assertSame("a ***.868.097-**\n**.***.***/****-** b", DocumentScan::mask("a " . self::CPF . "\n" . self::CNPJ . " b"));
    }

    public function testMaskingAgainChangesNothing(): void
    {
        $masked = DocumentScan::mask("cpf " . self::CPF . " " . self::CNPJ);
        self::assertSame($masked, DocumentScan::mask($masked));
    }

    public function testGoesOnFromTheNextPositionAfterARefusedCandidate(): void
    {
        self::assertCount(1, DocumentScan::find("172.868.097-26." . self::CPF));
        self::assertSame([], DocumentScan::find("00000000000000 111.111.111-11"));
        self::assertSame([], DocumentScan::find("00.000.000/0000-00"));
    }

    public function testFindsNothingInAnEmptyText(): void
    {
        self::assertSame([], DocumentScan::find(""));
        self::assertSame("", DocumentScan::mask(""));
    }

    public function testRefusesTextThatIsNotUtf8WithRuleR1(): void
    {
        foreach (["\xff", "a\xed\xa0\x80"] as $bad) {
            $this->expectRule('documentScan.find', fn() => DocumentScan::find($bad));
            $this->expectRule('documentScan.mask', fn() => DocumentScan::mask($bad));
        }
    }

    public function testTakesMillionCodePointsAndRefusesOneMore(): void
    {
        $tail = " " . self::CPF;
        $text = str_repeat("😀", self::MAX - strlen($tail)) . $tail;
        self::assertEquals([new DocumentMatch('cpf', self::CPF, self::MAX - 11, self::MAX)], DocumentScan::find($text));
        $this->expectRule('documentScan.find', fn() => DocumentScan::find($text . " "));
        $this->expectRule('documentScan.mask', fn() => DocumentScan::mask($text . " "));
    }

    #[RunInSeparateProcess]
    public function testAPcreLimitIsALogicExceptionNotAnEmptyAnswer(): void
    {
        // 10 lets the UTF-8 check pass and the search run out (checked on PCRE2 in nixpkgs).
        ini_set('pcre.backtrack_limit', '10');
        $this->expectException(\LogicException::class);
        DocumentScan::mask(str_repeat(' ', 200) . self::CPF . str_repeat(' ', 50));
    }

    /** Skip-coverage: a timing sweep. The covered tests above run every branch of the search. */
    #[Group('skip-coverage')]
    public function testAnswersFastOnTextFullOfNearMatches(): void
    {
        $start = hrtime(true);
        self::assertSame([], DocumentScan::find(str_repeat("172.868.097-26.", 60_000)));
        self::assertLessThan(5e9, hrtime(true) - $start);
    }

    private function expectRule(string $fn, \Closure $call): void
    {
        try {
            $call();
            self::fail('expected invalid_input');
        } catch (BrasilInterfaceException $e) {
            self::assertSame([ErrorKind::InvalidInput, $fn, 'documentScan.R1'], [$e->kind, $e->function, $e->rule]);
        }
    }
}
