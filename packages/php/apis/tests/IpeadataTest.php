<?php

declare(strict_types=1);

namespace BrasilInterface\Apis\Tests;

use BrasilInterface\Apis\ApiErrorKind;
use BrasilInterface\Apis\BrasilInterfaceApiException;
use BrasilInterface\Apis\Ipeadata;
use PHPUnit\Framework\TestCase;

final class IpeadataTest extends TestCase
{
    public function testEmptyCodeAndInvalidOptionsFailBeforeRequest(): void
    {
        try {
            Ipeadata::getMetadata('');
            self::fail('expected invalid_argument');
        } catch (BrasilInterfaceApiException $e) {
            self::assertSame(ApiErrorKind::InvalidArgument, $e->kind);
        }

        try {
            Ipeadata::getValues('PRECOS12_IPCA12', timeout: 0);
            self::fail('expected invalid_argument');
        } catch (BrasilInterfaceApiException $e) {
            self::assertSame(ApiErrorKind::InvalidArgument, $e->kind);
        }
    }
}
