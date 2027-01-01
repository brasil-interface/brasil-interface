<?php

declare(strict_types=1);

namespace BrasilInterface\Apis\Tests;

use BrasilInterface\Apis\Internal\Http;
use BrasilInterface\Apis\Internal\JsonLimits;
use PHPUnit\Framework\TestCase;

/** The checks of a JSON body before it is parsed (DEC-800, DEC-801). */
final class JsonLimitsTest extends TestCase
{
    public function testABodyIsReadableWithinTheLimitsAndWithNoLoneSurrogate(): void
    {
        $bodies = [
            [str_repeat('[', 100) . str_repeat(']', 100), true],
            [str_repeat('[', 101) . str_repeat(']', 101), false],
            [str_repeat('{"a":', 101) . '1' . str_repeat('}', 101), false],
            ['[' . str_repeat('[],', 101) . '1]', true],
            ['["' . str_repeat('[', 101) . '"]', true],
            ['["\\"' . str_repeat('[', 101) . '\\\\"]', true],
            ['[' . str_repeat('9', 10000) . ']', true],
            ['[' . str_repeat('9', 10001) . ']', false],
            [str_repeat('9', 10001), false],
            ['["' . str_repeat('9', 10001) . '"]', true],
            ['["' . str_repeat('9', 10001) . '",' . str_repeat('9', 10001) . ']', false],
            ['[' . str_repeat('9', 10001) . ',"a"]', false],
            ['["\\ud83d\\uDE00"]', true],
            ['["\\\\ud800"]', true],
            ['["\\uD7ff"]', true],
            ['["\\ud800"]', false],
            ['["\\uDC00"]', false],
            ['["\\ude00\\ud83d"]', false],
            ['["\\ud83dx"]', false],
            ['["\\uD83D\\u0041"]', false],
            ['["\\n\\ud83d\\ud83d"]', false],
            ['"abc', true],
            ['"abc\\', true],
            ['', true],
        ];
        foreach ($bodies as [$body, $readable]) {
            self::assertSame($readable, JsonLimits::readable($body), substr($body, 0, 40));
        }
    }

    public function testEachDecoderRefusesABodyOverALimit(): void
    {
        $client = Http::client('x.y', 'https://api.example.test', null, 10, null);
        $deep = str_repeat('[', 101) . str_repeat(']', 101);
        self::assertNull(Http::decode($deep));
        self::assertNull(Http::decodeSigned($deep));
        self::assertNull(Http::decodeKeepingNumbers($client, $deep));
    }
}
