<?php

declare(strict_types=1);

namespace BrasilInterface\Tests;

use BrasilInterface\BrasilInterfaceException;
use BrasilInterface\ErrorKind;
use BrasilInterface\Sped;
use BrasilInterface\SpedCheckResult;
use BrasilInterface\SpedIssue;
use PHPUnit\Framework\TestCase;

final class SpedTest extends TestCase
{
    public function testValidFileWithTrailingNewlineAndCrlf(): void
    {
        $content = "|0000|018|0|01062026|30062026|EMPRESA EXEMPLO|\r\n"
            . "|0001|0|\r\n"
            . "|9900|0000|1|\r\n"
            . "|9900|0001|1|\r\n"
            . "|9900|9900|5|\r\n"
            . "|9900|9990|1|\r\n"
            . "|9900|9999|1|\r\n"
            . "|9990|7|\r\n"
            . "|9999|9|\r\n";

        $result = Sped::checkStructure($content);

        self::assertEquals(new SpedCheckResult(true, 9, []), $result);
    }

    public function testValidFileWithoutTrailingNewlineAndSameDate(): void
    {
        $content = "|0000|018|0|29022024|29022024|EMPRESA|\n|9999|2|";

        $result = Sped::checkStructure($content);

        self::assertEquals(new SpedCheckResult(true, 2, []), $result);
    }

    public function testRejectsEmptyWhitespaceAndInvalidUtf8(): void
    {
        foreach (['', "  \t\r\n  ", "\u{00A0}", "\xff"] as $bad) {
            try {
                Sped::checkStructure($bad);
                self::fail('expected BrasilInterfaceException');
            } catch (BrasilInterfaceException $e) {
                self::assertSame(ErrorKind::InvalidInput, $e->kind);
                self::assertSame('sped.checkStructure', $e->function);
                self::assertSame('sped.R1', $e->rule);
            }
        }
    }

    public function testReportsBadFramingAndBadRegisterAndMissingEnvelope(): void
    {
        $content = "no pipes\n|\n||\n|abc1|\n|9999|5|\n";

        $result = Sped::checkStructure($content);

        self::assertFalse($result->valid);
        self::assertSame(5, $result->lineCount);
        self::assertEquals([
            new SpedIssue(1, '', 'bad_framing', "line must start and end with '|'"),
            new SpedIssue(2, '', 'bad_framing', "line must start and end with '|'"),
            new SpedIssue(3, '', 'bad_register', 'invalid register code: '),
            new SpedIssue(4, 'abc1', 'bad_register', 'invalid register code: abc1'),
            new SpedIssue(1, '9999', 'missing_opening', 'first line must be register 0000'),
        ], $result->issues);
    }

    public function testReportsMissingOpeningAndClosingWhenNoValidLines(): void
    {
        $result = Sped::checkStructure('bad');

        self::assertEquals(new SpedCheckResult(false, 1, [
            new SpedIssue(1, '', 'bad_framing', "line must start and end with '|'"),
            new SpedIssue(1, '', 'missing_opening', 'first line must be register 0000'),
            new SpedIssue(1, '', 'missing_closing', 'last line must be register 9999'),
        ]), $result);
    }

    public function testReportsMissingOpeningAndClosingForWrongRegisters(): void
    {
        $result = Sped::checkStructure("|0001|0|\n|0001|0|\n");

        self::assertEquals(new SpedCheckResult(false, 2, [
            new SpedIssue(1, '0001', 'missing_opening', 'first line must be register 0000'),
            new SpedIssue(2, '0001', 'missing_closing', 'last line must be register 9999'),
        ]), $result);
    }

    public function testReportsMissingClosingWhenLastLineIsMalformed(): void
    {
        $result = Sped::checkStructure("|0000|018|0|01062026|30062026|\n|9999|3|\nbad");

        self::assertEquals([
            new SpedIssue(3, '', 'bad_framing', "line must start and end with '|'"),
            new SpedIssue(3, '9999', 'missing_closing', 'last line must be register 9999'),
        ], $result->issues);
    }

    public function testReportsDateRangeIssuesAndIgnoresIncompleteDates(): void
    {
        $invalidIni = Sped::checkStructure("|0000|018|0|29022023|30062026|\n|9999|2|\n");
        self::assertEquals([
            new SpedIssue(1, '0000', 'invalid_date_range', 'invalid DT_INI or DT_FIN date'),
        ], $invalidIni->issues);

        $invalidFin = Sped::checkStructure("|0000|018|0|01062026|31062026|\n|9999|2|\n");
        self::assertEquals([
            new SpedIssue(1, '0000', 'invalid_date_range', 'invalid DT_INI or DT_FIN date'),
        ], $invalidFin->issues);

        $reversed = Sped::checkStructure("|0000|018|0|30062026|01062026|\n|9999|2|\n");
        self::assertEquals([
            new SpedIssue(1, '0000', 'invalid_date_range', 'DT_INI is after DT_FIN'),
        ], $reversed->issues);

        $incomplete = Sped::checkStructure("|0000|018|0|\n|9999|2|\n");
        self::assertTrue($incomplete->valid);
    }

    public function testReportsCountMismatchesForBlock9Registers(): void
    {
        $content = "|0000|018|0|01062026|30062026|\n"
            . "|9900|C100|1|\n"
            . "|9900|9900|abc|\n"
            . "|9900|\n"
            . "|9990|99|\n"
            . "|9999|x|\n";

        $result = Sped::checkStructure($content);

        self::assertFalse($result->valid);
        self::assertSame(6, $result->lineCount);
        self::assertEquals([
            new SpedIssue(2, '9900', 'register_count_mismatch', 'register C100 count mismatch: declared 1, actual 0'),
            new SpedIssue(3, '9900', 'register_count_mismatch', 'register 9900 count mismatch: declared abc, actual 3'),
            new SpedIssue(4, '9900', 'register_count_mismatch', 'register  count mismatch: declared , actual 0'),
            new SpedIssue(5, '9990', 'block9_count_mismatch', 'block 9 count mismatch: declared 99, actual 5'),
            new SpedIssue(6, '9999', 'line_count_mismatch', 'line count mismatch: declared x, actual 6'),
            new SpedIssue(0, '0000', 'missing_register_count', 'missing 9900 count for register 0000'),
            new SpedIssue(0, '9990', 'missing_register_count', 'missing 9900 count for register 9990'),
            new SpedIssue(0, '9999', 'missing_register_count', 'missing 9900 count for register 9999'),
        ], $result->issues);
    }

    public function testReportsOtherBlockCloserMismatchAndDuplicate9900(): void
    {
        $content = "|0000|018|0|01062026|30062026|\n"
            . "|0990|9|\n"
            . "|C990|1|\n"
            . "|9900|0000|1|\n"
            . "|9900|0000|1|\n"
            . "|9900|0990|1|\n"
            . "|9900|9900|5|\n"
            . "|9900|9999|1|\n"
            . "|9999|9|\n";

        $result = Sped::checkStructure($content);

        self::assertEquals([
            new SpedIssue(2, '0990', 'block_count_mismatch', 'block 0 count mismatch: declared 9, actual 2'),
            new SpedIssue(5, '9900', 'duplicate_register_count', 'duplicate 9900 count for register 0000'),
            new SpedIssue(0, 'C990', 'missing_register_count', 'missing 9900 count for register C990'),
        ], $result->issues);
    }
}
